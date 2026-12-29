//
//  PacketProcessor.swift
//  Aftershock
//
//  Tosses inbound FidoNet .PKT files and ZIP ARCmail bundles into MailStorage,
//  and packs outbound Netmail / Echomail messages into Type 2+ .PKT files for binkd polling.
//

import Foundation

public struct PacketProcessingSummary {
    public var bundlesUnpacked: Int = 0
    public var packetsProcessed: Int = 0
    public var messagesTossed: Int = 0
    public var duplicatesSkipped: Int = 0
    public var nonPacketFilesSaved: Int = 0
    public var badPackets: Int = 0
    public var areasTouched: Set<String> = []
}

public class PacketProcessor {

    private let storage: MailStorage
    private let logger: (String) -> Void
    private static let msgIdCounterKey = "AftershockLastMsgIdSerial"
    private static let serialQueue = DispatchQueue(label: "com.asvcorp.Aftershock.MsgIdSerial")

    public init(
        storage: MailStorage = .shared,
        logger: @escaping (String) -> Void = { Logger.instance.log(message: $0) }
    ) {
        self.storage = storage
        self.logger = logger
    }

    // MARK: - Inbound Tossing

    /// Processes all files currently in the inbound spool directory:
    /// - Extracts `.pkt` files from ZIP ARCmail bundles (`.mo0`..`.su9`, `.zip`, or PK signature)
    /// - Parses Type 2 / Type 2+ `.pkt` packets
    /// - Tosses Netmail and Echomail messages into `MailStorage` with deduplication
    /// - Moves corrupted packets to `bad/` and non-packet files (e.g. `.tic`) to `files/`
    @discardableResult
    public func processInboundDirectory(settings: InstanceSettings? = GlobalSettings.instance.settings) -> PacketProcessingSummary {
        var summary = PacketProcessingSummary()
        let defaultCodepage = FidoCodepage.resolve(setting: settings?.codepage ?? SettingsHelper.DEFAULT_CODEPAGE)
        let maxMessages = settings?.maxMsgNumber ?? SettingsHelper.DEFAULT_MAX_MESSAGES

        let inboundFiles = storage.listInboundFiles()
        if inboundFiles.isEmpty {
            logger("Tosser: no files in inbound queue")
            return summary
        }

        logger("Tosser: scanning \(inboundFiles.count) inbound file(s)...")

        for fileURL in inboundFiles {
            let filename = fileURL.lastPathComponent
            guard let data = try? Data(contentsOf: fileURL) else {
                logger("Tosser: failed to read \(filename)")
                storage.moveToBad(from: fileURL)
                summary.badPackets += 1
                continue
            }

            if ZipBundleExtractor.isZipData(data) || ZipBundleExtractor.isBundleFilename(filename) {
                processZipBundle(
                    data: data,
                    fileURL: fileURL,
                    defaultCodepage: defaultCodepage,
                    maxMessages: maxMessages,
                    summary: &summary
                )
            } else if filename.lowercased().hasSuffix(".pkt") {
                processSinglePacketData(
                    data: data,
                    sourceName: filename,
                    sourceURL: fileURL,
                    defaultCodepage: defaultCodepage,
                    maxMessages: maxMessages,
                    summary: &summary
                )
            } else {
                logger("Tosser: saved non-packet file \(filename) to files/")
                storage.moveToFiles(from: fileURL)
                summary.nonPacketFilesSaved += 1
            }
        }

        logger("Tosser done: \(summary.packetsProcessed) pkt(s), \(summary.messagesTossed) msg(s) tossed, \(summary.duplicatesSkipped) dupe(s), \(summary.badPackets) bad")
        return summary
    }

    /// Imports an external `.pkt` or ZIP mail bundle into inbound and immediately tosses it.
    @discardableResult
    public func importAndToss(fileURL: URL, settings: InstanceSettings? = GlobalSettings.instance.settings) throws -> PacketProcessingSummary {
        let data = try Data(contentsOf: fileURL)
        _ = try storage.saveInboundFile(data: data, filename: fileURL.lastPathComponent)
        logger("Imported \(fileURL.lastPathComponent) (\(data.count) bytes)")
        return processInboundDirectory(settings: settings)
    }

    private func processZipBundle(
        data: Data,
        fileURL: URL,
        defaultCodepage: FidoCodepage,
        maxMessages: Int,
        summary: inout PacketProcessingSummary
    ) {
        let bundleName = fileURL.lastPathComponent
        do {
            let entries = try ZipBundleExtractor.extract(data: data)
            summary.bundlesUnpacked += 1
            logger("Tosser: unpacked bundle \(bundleName) (\(entries.count) entry/entries)")

            var hadBadEntry = false
            for entry in entries {
                if entry.filename.lowercased().hasSuffix(".pkt") {
                    let ok = tossPacketData(
                        entry.data,
                        sourceName: "\(bundleName):\(entry.filename)",
                        defaultCodepage: defaultCodepage,
                        maxMessages: maxMessages,
                        summary: &summary
                    )
                    if !ok { hadBadEntry = true }
                } else {
                    logger("Tosser: skipping non-pkt entry \(entry.filename) in \(bundleName)")
                }
            }

            if hadBadEntry {
                storage.moveToBad(from: fileURL)
            } else {
                try? FileManager.default.removeItem(at: fileURL)
            }
        } catch {
            logger("Tosser: bundle error in \(bundleName): \(error.localizedDescription)")
            storage.moveToBad(from: fileURL)
            summary.badPackets += 1
        }
    }

    private func processSinglePacketData(
        data: Data,
        sourceName: String,
        sourceURL: URL,
        defaultCodepage: FidoCodepage,
        maxMessages: Int,
        summary: inout PacketProcessingSummary
    ) {
        let ok = tossPacketData(
            data,
            sourceName: sourceName,
            defaultCodepage: defaultCodepage,
            maxMessages: maxMessages,
            summary: &summary
        )
        if ok {
            try? FileManager.default.removeItem(at: sourceURL)
        } else {
            storage.moveToBad(from: sourceURL)
        }
    }

    private func tossPacketData(
        _ data: Data,
        sourceName: String,
        defaultCodepage: FidoCodepage,
        maxMessages: Int,
        summary: inout PacketProcessingSummary
    ) -> Bool {
        do {
            let packet = try FidoPacket.parse(data: data, defaultCodepage: defaultCodepage)
            summary.packetsProcessed += 1
            logger("Tosser: \(sourceName) from \(packet.header.origAddress.string4D) (\(packet.messages.count) msg)")

            var toStore = [StoredMessage]()
            toStore.reserveCapacity(packet.messages.count)

            for msg in packet.messages {
                let tag = msg.normalizedAreaTag
                summary.areasTouched.insert(tag)

                let rawFrom = msg.isNetmail ? PacketProcessor.stripParenthesizedNumbers(from: msg.fromName) : msg.fromName
                let rawTo = msg.isNetmail ? PacketProcessor.stripParenthesizedNumbers(from: msg.toName) : msg.toName
                let rawSubject = msg.isNetmail ? PacketProcessor.stripParenthesizedNumbers(from: msg.subject) : msg.subject
                let cleanBody = msg.isNetmail ? PacketProcessor.stripParenthesizedNumbersInBody(msg.body) : msg.body

                let stored = StoredMessage(
                    areaTag: tag,
                    fromName: rawFrom.isEmpty ? "Unknown" : rawFrom,
                    toName: rawTo.isEmpty ? "All" : rawTo,
                    fromAddress: msg.origAddress.string4D,
                    toAddress: msg.destAddress.string4D,
                    subject: rawSubject.isEmpty ? "(no subject)" : rawSubject,
                    date: msg.date,
                    dateString: msg.dateString,
                    body: cleanBody,
                    kludges: msg.kludges,
                    msgId: msg.msgId,
                    replyId: msg.replyId,
                    isRead: false,
                    isOutbound: false,
                    isSent: false,
                    attributesRaw: msg.attributes.rawValue
                )
                toStore.append(stored)
            }

            let inserted = storage.addMessages(toStore, maxMessagesPerArea: maxMessages)
            summary.messagesTossed += inserted
            summary.duplicatesSkipped += max(0, toStore.count - inserted)
            return true
        } catch {
            logger("Tosser: invalid packet \(sourceName): \(error.localizedDescription)")
            summary.badPackets += 1
            return false
        }
    }

    // MARK: - Formatting & Sanitization Helpers

    /// Removes standalone numbers in parentheses (e.g. "Re(2): ...", "Subject (1)", "Sysop (2)")
    /// that remote FidoNet nodes or mailers append to Netmail replies, while preserving non-numeric
    /// parenthetical text and FTN addresses such as "(2:292/854)".
    public static func stripParenthesizedNumbers(from text: String) -> String {
        var result = text
        if let reRegex = try? NSRegularExpression(pattern: "(?i)\\bRe[ \\t]*\\([ \\t]*\\d+[ \\t]*\\)[ \\t]*:", options: []) {
            let range = NSRange(result.startIndex..., in: result)
            result = reRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "Re:")
        }
        if let numParenRegex = try? NSRegularExpression(pattern: "[ \\t]*\\([ \\t]*\\d+[ \\t]*\\)", options: []) {
            let range = NSRange(result.startIndex..., in: result)
            result = numParenRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Removes standalone numbers in parentheses (e.g. "(362)") from each line of a Netmail body
    /// while preserving line breaks, leading indentation, and FTN addresses such as "(2:292/854)".
    public static func stripParenthesizedNumbersInBody(_ body: String) -> String {
        guard let midRegex = try? NSRegularExpression(pattern: "[ \\t]*\\([ \\t]*\\d+[ \\t]*\\)", options: []),
              let leadRegex = try? NSRegularExpression(pattern: "^([ \\t]*)\\([ \\t]*\\d+[ \\t]*\\)[ \\t]*", options: []) else {
            return body
        }
        let lines = body.components(separatedBy: "\n")
        let cleaned = lines.map { line -> String in
            var updated = line
            let leadRange = NSRange(updated.startIndex..., in: updated)
            updated = leadRegex.stringByReplacingMatches(in: updated, options: [], range: leadRange, withTemplate: "$1")
            let midRange = NSRange(updated.startIndex..., in: updated)
            updated = midRegex.stringByReplacingMatches(in: updated, options: [], range: midRange, withTemplate: "")
            return updated
        }
        return cleaned.joined(separator: "\n")
    }

    /// Formats the FidoNet tearline (`--- ...`) from settings (falling back to AfterShock/iOS version).
    public static func formattedTearline(
        tearlineSetting: String?,
        version: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2"
    ) -> String {
        let trimmed = (tearlineSetting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "--- AfterShock/iOS \(version)"
        }
        return trimmed.hasPrefix("---") ? trimmed : "--- \(trimmed)"
    }

    /// Formats the FidoNet origin line (` * Origin: ... (zone:net/node[.point])`) from settings.
    public static func formattedOriginLine(
        originSetting: String?,
        stationName: String?,
        address: FTNAddress?
    ) -> String {
        let trimmedOrigin = (originSetting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedOrigin.hasPrefix(" * Origin:") {
            return trimmedOrigin
        }
        let trimmedStation = (stationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let originText: String
        if !trimmedOrigin.isEmpty {
            originText = trimmedOrigin
        } else if !trimmedStation.isEmpty {
            originText = trimmedStation
        } else {
            originText = "AfterShock/iOS"
        }
        if let addr = address {
            return " * Origin: \(originText) (\(addr.string4D))"
        }
        return " * Origin: \(originText)"
    }

    // MARK: - Outbound Packing

    /// Creates an outbound message, saves it to MailStorage, and packs a Type 2+ `.pkt` file
    /// into the outbound spool directory ready for transmission during the next Binkp poll.
    @discardableResult
    public func composeAndPackMessage(
        areaTag: String,
        toName: String,
        destAddress: FTNAddress?,
        subject: String,
        body: String,
        replyToMsgId: String? = nil,
        settings: InstanceSettings
    ) throws -> (storedMessage: StoredMessage, packetURL: URL) {
        guard let origAddress = settings.primaryAddress else {
            throw SettingsHelper.SettingsError.noSystemAddress
        }

        let normalizedArea = areaTag.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isNetmail = normalizedArea.isEmpty
            || normalizedArea == MailStorage.netmailTag
            || normalizedArea == MailStorage.sentNetmailTag
        let effectiveDest = isNetmail ? (destAddress ?? settings.uplinkFtnAddress) : settings.uplinkFtnAddress

        let codepage = FidoCodepage.resolve(setting: settings.codepage)
        let now = Date()
        let serialHex = PacketProcessor.nextMsgIdSerialHex()
        let msgId = "\(origAddress.string4D) \(serialHex)"

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2"
        let pidKludge = "PID: AfterShock/iOS \(version)"
        let tzutcKludge = "TZUTC: \(FidoPacket.formatTZUTC())"

        var kludges: [String] = []
        if isNetmail {
            kludges.append("INTL \(effectiveDest.string3D) \(origAddress.string3D)")
            if origAddress.point > 0 {
                kludges.append("FMPT \(origAddress.point)")
            }
            if effectiveDest.point > 0 {
                kludges.append("TOPT \(effectiveDest.point)")
            }
        }
        kludges.append("MSGID: \(msgId)")
        if let reply = replyToMsgId, !reply.isEmpty {
            kludges.append("REPLY: \(reply)")
        }
        kludges.append("CHRS: \(codepage.chrsKludgeValue)")
        kludges.append(pidKludge)
        kludges.append(tzutcKludge)

        let formattedTearline = PacketProcessor.formattedTearline(tearlineSetting: settings.tearline, version: version)
        let formattedOrigin = PacketProcessor.formattedOriginLine(
            originSetting: settings.origin,
            stationName: settings.stationName,
            address: origAddress
        )

        var attrs: FidoMessageAttributes = [.local]
        if isNetmail {
            attrs.insert(.private)
        }

        let packedMsg = FidoPackedMessage(
            origAddress: origAddress,
            destAddress: effectiveDest,
            attributes: attrs,
            cost: 0,
            dateString: FidoPacket.formatFTS1Date(now),
            date: now,
            toName: toName,
            fromName: settings.sysopName,
            subject: subject,
            areaTag: isNetmail ? nil : normalizedArea,
            body: body,
            kludges: kludges,
            msgId: msgId,
            replyId: replyToMsgId,
            charset: codepage,
            originLine: formattedOrigin,
            tearline: formattedTearline
        )

        let header = FidoPacketHeader(
            origAddress: origAddress,
            destAddress: settings.uplinkFtnAddress,
            date: now,
            password: settings.effectivePacketPassword
        )

        let packet = FidoPacket(header: header, messages: [packedMsg])
        let packetData = packet.serialize(codepage: codepage, replaceRussianN: settings.replaceRussianN)
        let pktFilename = "\(serialHex).pkt"
        let packetURL = try storage.writeOutboundFile(data: packetData, filename: pktFilename)

        let normalizedDisplayBody = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let bodyLines = normalizedDisplayBody.components(separatedBy: "\n")
        var displayBody = normalizedDisplayBody
        if !bodyLines.contains(where: { $0.hasPrefix("---") }) {
            if !displayBody.hasSuffix("\n") && !displayBody.isEmpty {
                displayBody += "\n"
            }
            displayBody += formattedTearline
        }
        if !bodyLines.contains(where: { $0.hasPrefix(" * Origin:") }) {
            if !displayBody.hasSuffix("\n") && !displayBody.isEmpty {
                displayBody += "\n"
            }
            displayBody += formattedOrigin
        }

        let targetStorageArea = isNetmail ? MailStorage.sentNetmailTag : normalizedArea
        let stored = StoredMessage(
            areaTag: targetStorageArea,
            fromName: settings.sysopName,
            toName: toName,
            fromAddress: origAddress.string4D,
            toAddress: effectiveDest.string4D,
            subject: subject,
            date: now,
            dateString: packedMsg.dateString,
            body: displayBody,
            kludges: kludges,
            msgId: msgId,
            replyId: replyToMsgId,
            isRead: true,
            isOutbound: true,
            isSent: false,
            attributesRaw: attrs.rawValue
        )
        storage.addMessages([stored], maxMessagesPerArea: settings.maxMsgNumber)

        logger("Packed outbound \(isNetmail ? "Netmail" : normalizedArea) -> \(pktFilename) (\(packetData.count) bytes)")
        return (stored, packetURL)
    }

    public static func nextMsgIdSerialHex() -> String {
        return serialQueue.sync {
            let nowSec = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970))
            let last = UInt32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: msgIdCounterKey))
            let next = nowSec > last ? nowSec : (last &+ 1)
            UserDefaults.standard.set(Int(truncatingIfNeeded: next), forKey: msgIdCounterKey)
            return String(format: "%08x", next)
        }
    }
}
