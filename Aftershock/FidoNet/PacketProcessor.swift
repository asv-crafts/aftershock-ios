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

                let stored = StoredMessage(
                    areaTag: tag,
                    fromName: msg.fromName.isEmpty ? "Unknown" : msg.fromName,
                    toName: msg.toName.isEmpty ? "All" : msg.toName,
                    fromAddress: msg.origAddress.string4D,
                    toAddress: msg.destAddress.string4D,
                    subject: msg.subject.isEmpty ? "(no subject)" : msg.subject,
                    date: msg.date,
                    dateString: msg.dateString,
                    body: msg.body,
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
        let isNetmail = normalizedArea.isEmpty || normalizedArea == MailStorage.netmailTag
        let effectiveDest = isNetmail ? (destAddress ?? settings.uplinkFtnAddress) : settings.uplinkFtnAddress

        let codepage = FidoCodepage.resolve(setting: settings.codepage)
        let now = Date()
        let serialHex = PacketProcessor.nextMsgIdSerialHex()
        let msgId = "\(origAddress.string4D) \(serialHex)"

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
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

        let tearlineText = settings.tearline.isEmpty ? "AfterShock/iOS \(version)" : settings.tearline
        let originText = settings.origin.isEmpty ? settings.stationName : settings.origin
        let formattedOrigin = isNetmail ? nil : " * Origin: \(originText) (\(origAddress.string4D))"
        let formattedTearline = "--- \(tearlineText)"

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

        var displayBody = body
        if !displayBody.hasSuffix("\n") && !displayBody.isEmpty {
            displayBody += "\n"
        }
        displayBody += formattedTearline
        if let originLine = formattedOrigin {
            displayBody += "\n\(originLine)"
        }

        let stored = StoredMessage(
            areaTag: isNetmail ? MailStorage.netmailTag : normalizedArea,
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
