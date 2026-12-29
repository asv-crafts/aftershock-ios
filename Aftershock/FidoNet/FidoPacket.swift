//
//  FidoPacket.swift
//  Aftershock
//
//  FTS-0001 & FSC-0039 (Type 2+) FidoNet Mail Packet (.PKT) binary parser and serializer.
//

import Foundation

public struct FidoMessageAttributes: OptionSet {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let `private`    = FidoMessageAttributes(rawValue: 0x0001)
    public static let crash        = FidoMessageAttributes(rawValue: 0x0002)
    public static let received     = FidoMessageAttributes(rawValue: 0x0004)
    public static let sent         = FidoMessageAttributes(rawValue: 0x0008)
    public static let fileAttach   = FidoMessageAttributes(rawValue: 0x0010)
    public static let inTransit    = FidoMessageAttributes(rawValue: 0x0020)
    public static let orphan       = FidoMessageAttributes(rawValue: 0x0040)
    public static let killSent     = FidoMessageAttributes(rawValue: 0x0080)
    public static let local        = FidoMessageAttributes(rawValue: 0x0100)
    public static let hold         = FidoMessageAttributes(rawValue: 0x0200)
    public static let fileRequest  = FidoMessageAttributes(rawValue: 0x0800)
    public static let returnReceiptRequest = FidoMessageAttributes(rawValue: 0x1000)
    public static let isReturnReceipt      = FidoMessageAttributes(rawValue: 0x2000)
    public static let auditRequest = FidoMessageAttributes(rawValue: 0x4000)
    public static let fileUpdate   = FidoMessageAttributes(rawValue: 0x8000)
}

public enum FidoPacketError: Error, LocalizedError {
    case packetTooShort
    case unsupportedPacketVersion(UInt16)
    case malformedMessageHeader(offset: Int)
    case truncatedMessage(offset: Int)

    public var errorDescription: String? {
        switch self {
        case .packetTooShort:
            return "Packet file is shorter than the 58-byte FTS-0001 header"
        case .unsupportedPacketVersion(let version):
            return "Unsupported FidoNet packet version: \(version)"
        case .malformedMessageHeader(let offset):
            return "Malformed packed message header at offset \(offset)"
        case .truncatedMessage(let offset):
            return "Unexpected end of packet while reading message at offset \(offset)"
        }
    }
}

/// FTS-0001 / FSC-0039 Type 2+ Packet Header (58 bytes)
public struct FidoPacketHeader {
    public var origAddress: FTNAddress
    public var destAddress: FTNAddress
    public var date: Date
    public var password: String
    public var prodCodeLo: UInt8
    public var prodCodeHi: UInt8
    public var prodRevMajor: UInt8
    public var prodRevMinor: UInt8
    public var isType2Plus: Bool

    public init(
        origAddress: FTNAddress,
        destAddress: FTNAddress,
        date: Date = Date(),
        password: String = "",
        prodCodeLo: UInt8 = 0xFE,
        prodCodeHi: UInt8 = 0x00,
        prodRevMajor: UInt8 = 0,
        prodRevMinor: UInt8 = 1,
        isType2Plus: Bool = true
    ) {
        self.origAddress = FTNAddress(origAddress)
        self.destAddress = FTNAddress(destAddress)
        self.date = date
        self.password = password
        self.prodCodeLo = prodCodeLo
        self.prodCodeHi = prodCodeHi
        self.prodRevMajor = prodRevMajor
        self.prodRevMinor = prodRevMinor
        self.isType2Plus = isType2Plus
    }
}

/// Parsed or outbound FidoNet packed message.
public struct FidoPackedMessage {
    public var origAddress: FTNAddress
    public var destAddress: FTNAddress
    public var attributes: FidoMessageAttributes
    public var cost: UInt16
    public var dateString: String
    public var date: Date
    public var toName: String
    public var fromName: String
    public var subject: String
    /// Nil or "NETMAIL" for Netmail; uppercase echo tag (e.g. "FIDOTEST") for Echomail.
    public var areaTag: String?
    /// Human-readable message text (kludges and AREA line stripped).
    public var body: String
    /// Control / kludge lines (without leading SOH 0x01) plus SEEN-BY lines.
    public var kludges: [String]
    public var msgId: String?
    public var replyId: String?
    public var charset: FidoCodepage?
    public var originLine: String?
    public var tearline: String?

    public var isNetmail: Bool {
        guard let tag = areaTag, !tag.isEmpty else { return true }
        return tag.uppercased() == "NETMAIL"
    }

    public var normalizedAreaTag: String {
        if isNetmail {
            return "NETMAIL"
        }
        return (areaTag ?? "NETMAIL").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public init(
        origAddress: FTNAddress,
        destAddress: FTNAddress,
        attributes: FidoMessageAttributes = [],
        cost: UInt16 = 0,
        dateString: String? = nil,
        date: Date = Date(),
        toName: String,
        fromName: String,
        subject: String,
        areaTag: String? = nil,
        body: String,
        kludges: [String] = [],
        msgId: String? = nil,
        replyId: String? = nil,
        charset: FidoCodepage? = nil,
        originLine: String? = nil,
        tearline: String? = nil
    ) {
        self.origAddress = FTNAddress(origAddress)
        self.destAddress = FTNAddress(destAddress)
        self.attributes = attributes
        self.cost = cost
        self.date = date
        self.dateString = dateString ?? FidoPacket.formatFTS1Date(date)
        self.toName = toName
        self.fromName = fromName
        self.subject = subject
        self.areaTag = areaTag
        self.body = body
        self.kludges = kludges
        self.msgId = msgId
        self.replyId = replyId
        self.charset = charset
        self.originLine = originLine
        self.tearline = tearline
    }
}

public struct FidoPacket {
    public var header: FidoPacketHeader
    public var messages: [FidoPackedMessage]

    public static let headerSize = 58
    public static let packetVersion2: UInt16 = 2
    public static let messageType2: UInt16 = 2

    public init(header: FidoPacketHeader, messages: [FidoPackedMessage]) {
        self.header = header
        self.messages = messages
    }

    // MARK: - Parsing

    /// Parses a binary FTS-0001 / FSC-0039 Type 2+ `.pkt` payload.
    public static func parse(data rawData: Data, defaultCodepage: FidoCodepage = .cp437) throws -> FidoPacket {
        let data = rawData.startIndex == 0 ? rawData : Data(rawData)
        guard data.count >= headerSize else {
            throw FidoPacketError.packetTooShort
        }

        let origNodeRaw = readUInt16LE(data, at: 0)
        let destNodeRaw = readUInt16LE(data, at: 2)
        let year = Int(readUInt16LE(data, at: 4))
        let monthZeroBased = Int(readUInt16LE(data, at: 6))
        let day = Int(readUInt16LE(data, at: 8))
        let hour = Int(readUInt16LE(data, at: 10))
        let minute = Int(readUInt16LE(data, at: 12))
        let second = Int(readUInt16LE(data, at: 14))
        // baud at 16
        let pktVersion = readUInt16LE(data, at: 18)
        guard pktVersion == packetVersion2 else {
            throw FidoPacketError.unsupportedPacketVersion(pktVersion)
        }

        var origNet = Int(readUInt16LE(data, at: 20))
        let destNet = Int(readUInt16LE(data, at: 22))
        let prodCodeLo = data[data.startIndex + 24]
        let prodRevMajor = data[data.startIndex + 25]

        let pwdData = data.subdata(in: 26..<34)
        let pwdTrimmed = pwdData.prefix(while: { $0 != 0 })
        let password = String(data: pwdTrimmed, encoding: .ascii) ?? ""

        let qOrigZone = Int(readUInt16LE(data, at: 34))
        let qDestZone = Int(readUInt16LE(data, at: 36))
        let auxNet = Int(readUInt16LE(data, at: 38))
        let cwValidateCopy = readUInt16LE(data, at: 40)
        let prodCodeHi = data[data.startIndex + 42]
        let prodRevMinor = data[data.startIndex + 43]
        let capWord = readUInt16LE(data, at: 44)
        let origZone2Plus = Int(readUInt16LE(data, at: 46))
        let destZone2Plus = Int(readUInt16LE(data, at: 48))
        let origPoint2Plus = Int(readUInt16LE(data, at: 50))
        let destPoint2Plus = Int(readUInt16LE(data, at: 52))

        let swappedCap = ((capWord & 0x00FF) << 8) | ((capWord & 0xFF00) >> 8)
        let isType2Plus = (capWord != 0) && (cwValidateCopy == swappedCap) && ((capWord & 0x0001) != 0)

        var origZone = qOrigZone > 0 ? qOrigZone : FTNAddress.defaultZone
        var destZone = qDestZone > 0 ? qDestZone : FTNAddress.defaultZone
        var origPoint = 0
        var destPoint = 0

        if isType2Plus {
            if origZone2Plus > 0 { origZone = origZone2Plus }
            if destZone2Plus > 0 { destZone = destZone2Plus }
            origPoint = origPoint2Plus
            destPoint = destPoint2Plus
            if origNet == 0xFFFF && auxNet != 0 {
                origNet = auxNet
            }
        }

        let headerDate = makeDate(year: year, month: monthZeroBased + 1, day: day, hour: hour, minute: minute, second: second) ?? Date()
        let header = FidoPacketHeader(
            origAddress: FTNAddress(zone: origZone, net: origNet, node: Int(origNodeRaw), point: origPoint),
            destAddress: FTNAddress(zone: destZone, net: destNet, node: Int(destNodeRaw), point: destPoint),
            date: headerDate,
            password: password,
            prodCodeLo: prodCodeLo,
            prodCodeHi: prodCodeHi,
            prodRevMajor: prodRevMajor,
            prodRevMinor: prodRevMinor,
            isType2Plus: isType2Plus
        )

        var messages = [FidoPackedMessage]()
        var offset = headerSize

        while offset + 2 <= data.count {
            let msgType = readUInt16LE(data, at: offset)
            if msgType == 0x0000 {
                break // Standard FTS-0001 end-of-packet terminator
            }
            guard msgType == messageType2 else {
                throw FidoPacketError.malformedMessageHeader(offset: offset)
            }
            guard offset + 34 <= data.count else {
                throw FidoPacketError.truncatedMessage(offset: offset)
            }

            let msgOrigNode = Int(readUInt16LE(data, at: offset + 2))
            let msgDestNode = Int(readUInt16LE(data, at: offset + 4))
            let msgOrigNet = Int(readUInt16LE(data, at: offset + 6))
            let msgDestNet = Int(readUInt16LE(data, at: offset + 8))
            let attrRaw = readUInt16LE(data, at: offset + 10)
            let cost = readUInt16LE(data, at: offset + 12)

            let dateSlice = data.subdata(in: (offset + 14)..<(offset + 34))
            let dateTrimmed = dateSlice.prefix(while: { $0 != 0 })
            let dateStr = (String(data: dateTrimmed, encoding: .ascii) ?? "").trimmingCharacters(in: .whitespaces)

            var cursor = offset + 34
            guard let toBytes = readNullTerminated(data, from: &cursor),
                  let fromBytes = readNullTerminated(data, from: &cursor),
                  let subjBytes = readNullTerminated(data, from: &cursor),
                  let bodyBytes = readNullTerminated(data, from: &cursor) else {
                throw FidoPacketError.truncatedMessage(offset: offset)
            }

            // Detect charset from raw kludges before decoding strings
            let detectedCharset = detectCharset(inRawBody: bodyBytes)
            let effectiveCodepage = detectedCharset ?? defaultCodepage

            let toName = effectiveCodepage.decode(toBytes).trimmingCharacters(in: .whitespacesAndNewlines)
            let fromName = effectiveCodepage.decode(fromBytes).trimmingCharacters(in: .whitespacesAndNewlines)
            let subject = effectiveCodepage.decode(subjBytes).trimmingCharacters(in: .whitespacesAndNewlines)

            // Strip FTS-0001 soft-CR (0x8D) only for non-Cyrillic codepages (in CP866 0x8D is Cyrillic 'Н')
            let cleanedBodyBytes: Data
            if effectiveCodepage == .cp866 || effectiveCodepage == .cp1251 || effectiveCodepage == .koi8r || effectiveCodepage == .utf8 {
                cleanedBodyBytes = bodyBytes
            } else {
                cleanedBodyBytes = Data(bodyBytes.filter { $0 != 0x8D })
            }

            let rawBodyString = effectiveCodepage.decode(cleanedBodyBytes)
            let parsedBody = parseBodyAndKludges(
                rawBody: rawBodyString,
                defaultOrig: FTNAddress(zone: header.origAddress.zone, net: msgOrigNet, node: msgOrigNode, point: 0),
                defaultDest: FTNAddress(zone: header.destAddress.zone, net: msgDestNet, node: msgDestNode, point: 0)
            )

            let parsedDate = parseFTS1Date(dateStr) ?? headerDate

            let message = FidoPackedMessage(
                origAddress: parsedBody.origAddress,
                destAddress: parsedBody.destAddress,
                attributes: FidoMessageAttributes(rawValue: attrRaw),
                cost: cost,
                dateString: dateStr,
                date: parsedDate,
                toName: toName,
                fromName: fromName,
                subject: subject,
                areaTag: parsedBody.areaTag,
                body: parsedBody.cleanBody,
                kludges: parsedBody.kludges,
                msgId: parsedBody.msgId,
                replyId: parsedBody.replyId,
                charset: detectedCharset,
                originLine: parsedBody.originLine,
                tearline: parsedBody.tearline
            )
            messages.append(message)
            offset = cursor
        }

        return FidoPacket(header: header, messages: messages)
    }

    // MARK: - Serialization

    /// Serializes this packet as a compliant FSC-0039 Type 2+ `.pkt` binary payload.
    public func serialize(codepage: FidoCodepage = .cp437, replaceRussianN: Bool = false) -> Data {
        var data = Data()
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: header.date)

        let year = UInt16(clamping: comps.year ?? 2026)
        let month = UInt16(clamping: max(0, (comps.month ?? 1) - 1))
        let day = UInt16(clamping: comps.day ?? 1)
        let hour = UInt16(clamping: comps.hour ?? 0)
        let minute = UInt16(clamping: comps.minute ?? 0)
        let second = UInt16(clamping: comps.second ?? 0)

        let origNode = UInt16(clamping: max(0, header.origAddress.node))
        let destNode = UInt16(clamping: max(0, header.destAddress.node))
        let origNet = UInt16(clamping: max(0, header.origAddress.net))
        let destNet = UInt16(clamping: max(0, header.destAddress.net))
        let origZone = UInt16(clamping: max(1, header.origAddress.zone))
        let destZone = UInt16(clamping: max(1, header.destAddress.zone))
        let origPoint = UInt16(clamping: max(0, header.origAddress.point))
        let destPoint = UInt16(clamping: max(0, header.destAddress.point))

        // 58-byte Type 2+ Packet Header
        appendUInt16LE(&data, origNode)          // 0..1
        appendUInt16LE(&data, destNode)          // 2..3
        appendUInt16LE(&data, year)              // 4..5
        appendUInt16LE(&data, month)             // 6..7
        appendUInt16LE(&data, day)               // 8..9
        appendUInt16LE(&data, hour)              // 10..11
        appendUInt16LE(&data, minute)            // 12..13
        appendUInt16LE(&data, second)            // 14..15
        appendUInt16LE(&data, 0)                 // 16..17 baud
        appendUInt16LE(&data, FidoPacket.packetVersion2) // 18..19 version = 2
        appendUInt16LE(&data, origNet)           // 20..21 origNet
        appendUInt16LE(&data, destNet)           // 22..23 destNet
        data.append(header.prodCodeLo)           // 24
        data.append(header.prodRevMajor)         // 25

        // 26..33: 8-byte NUL-padded ASCII password
        var pwdBytes = [UInt8](repeating: 0, count: 8)
        let rawPwd = Array(header.password.utf8.prefix(8))
        for (i, b) in rawPwd.enumerated() {
            pwdBytes[i] = b
        }
        data.append(contentsOf: pwdBytes)

        appendUInt16LE(&data, origZone)          // 34..35 qOrigZone
        appendUInt16LE(&data, destZone)          // 36..37 qDestZone
        appendUInt16LE(&data, origNet)           // 38..39 auxNet
        appendUInt16LE(&data, 0x0100)            // 40..41 cwValidateCopy (byte-swapped 0x0001)
        data.append(header.prodCodeHi)           // 42
        data.append(header.prodRevMinor)         // 43
        appendUInt16LE(&data, 0x0001)            // 44..45 capWord (Type 2+)
        appendUInt16LE(&data, origZone)          // 46..47 origZone
        appendUInt16LE(&data, destZone)          // 48..49 destZone
        appendUInt16LE(&data, origPoint)         // 50..51 origPoint
        appendUInt16LE(&data, destPoint)         // 52..53 destPoint
        appendUInt32LE(&data, 0)                 // 54..57 prodData

        // Packed Messages
        for msg in messages {
            let msgCodepage = msg.charset ?? codepage
            appendUInt16LE(&data, FidoPacket.messageType2)
            appendUInt16LE(&data, UInt16(clamping: max(0, msg.origAddress.node)))
            appendUInt16LE(&data, UInt16(clamping: max(0, msg.destAddress.node)))
            appendUInt16LE(&data, UInt16(clamping: max(0, msg.origAddress.net)))
            appendUInt16LE(&data, UInt16(clamping: max(0, msg.destAddress.net)))
            appendUInt16LE(&data, msg.attributes.rawValue)
            appendUInt16LE(&data, msg.cost)

            // 20-byte NUL-terminated FTS-0001 date
            var dateBytes = [UInt8](repeating: 0, count: 20)
            let formattedDate = msg.dateString.isEmpty ? FidoPacket.formatFTS1Date(msg.date) : msg.dateString
            let rawDate = Array(formattedDate.utf8.prefix(19))
            for (i, b) in rawDate.enumerated() {
                dateBytes[i] = b
            }
            data.append(contentsOf: dateBytes)

            // NUL-terminated To, From, Subject
            let toEncoded = msgCodepage.encode(String(msg.toName.prefix(35)), replaceRussianN: replaceRussianN)
            let fromEncoded = msgCodepage.encode(String(msg.fromName.prefix(35)), replaceRussianN: replaceRussianN)
            let subjEncoded = msgCodepage.encode(String(msg.subject.prefix(71)), replaceRussianN: replaceRussianN)

            data.append(toEncoded)
            data.append(0x00)
            data.append(fromEncoded)
            data.append(0x00)
            data.append(subjEncoded)
            data.append(0x00)

            // Assemble full message body with AREA, kludges, text, tearline, origin
            let fullBodyText = buildWireBody(for: msg, codepage: msgCodepage)
            let bodyEncoded = msgCodepage.encode(fullBodyText, replaceRussianN: replaceRussianN)
            data.append(bodyEncoded)
            data.append(0x00)
        }

        // 2-byte end-of-packet marker
        appendUInt16LE(&data, 0x0000)

        return data
    }

    // MARK: - Body & Kludge Assembly / Parsing

    private func buildWireBody(for msg: FidoPackedMessage, codepage: FidoCodepage) -> String {
        var lines = [String]()

        if !msg.isNetmail {
            lines.append("AREA:\(msg.normalizedAreaTag)")
        }

        var hasINTL = false
        var hasFMPT = false
        var hasTOPT = false
        var hasMSGID = false
        var hasREPLY = false
        var hasCHRS = false

        for kludge in msg.kludges {
            let trimmed = kludge.trimmingCharacters(in: .newlines)
            if trimmed.isEmpty { continue }
            let upper = trimmed.uppercased()
            if upper.hasPrefix("INTL ") { hasINTL = true }
            if upper.hasPrefix("FMPT ") { hasFMPT = true }
            if upper.hasPrefix("TOPT ") { hasTOPT = true }
            if upper.hasPrefix("MSGID:") { hasMSGID = true }
            if upper.hasPrefix("REPLY:") { hasREPLY = true }
            if upper.hasPrefix("CHRS:") || upper.hasPrefix("CHARSET:") { hasCHRS = true }

            if upper.hasPrefix("SEEN-BY:") {
                continue // appended at end for echomail
            }
            lines.append("\u{01}\(trimmed)")
        }

        if msg.isNetmail {
            if !hasINTL {
                lines.append("\u{01}INTL \(msg.destAddress.string3D) \(msg.origAddress.string3D)")
            }
            if !hasFMPT && msg.origAddress.point > 0 {
                lines.append("\u{01}FMPT \(msg.origAddress.point)")
            }
            if !hasTOPT && msg.destAddress.point > 0 {
                lines.append("\u{01}TOPT \(msg.destAddress.point)")
            }
        }

        if !hasMSGID, let msgId = msg.msgId, !msgId.isEmpty {
            lines.append("\u{01}MSGID: \(msgId)")
        }
        if !hasREPLY, let replyId = msg.replyId, !replyId.isEmpty {
            lines.append("\u{01}REPLY: \(replyId)")
        }
        if !hasCHRS {
            lines.append("\u{01}CHRS: \(codepage.chrsKludgeValue)")
        }

        // Normalize message text line endings to \r
        let normalizedBody = msg.body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let bodyLines = normalizedBody.components(separatedBy: "\n")
        lines.append(contentsOf: bodyLines)

        if let tearline = msg.tearline, !tearline.isEmpty {
            let formattedTear = tearline.hasPrefix("---") ? tearline : "--- \(tearline)"
            if !bodyLines.contains(where: { $0.hasPrefix("---") }) {
                lines.append(formattedTear)
            }
        }

        if !msg.isNetmail, let origin = msg.originLine, !origin.isEmpty {
            let formattedOrigin = origin.hasPrefix(" * Origin:") ? origin : " * Origin: \(origin)"
            if !bodyLines.contains(where: { $0.hasPrefix(" * Origin:") }) {
                lines.append(formattedOrigin)
            }
        }

        // Append SEEN-BY lines if provided in kludges
        for kludge in msg.kludges where kludge.uppercased().hasPrefix("SEEN-BY:") {
            lines.append(kludge)
        }

        return lines.joined(separator: "\r") + "\r"
    }

    private struct ParsedBodyResult {
        var areaTag: String?
        var origAddress: FTNAddress
        var destAddress: FTNAddress
        var kludges: [String]
        var msgId: String?
        var replyId: String?
        var originLine: String?
        var tearline: String?
        var cleanBody: String
    }

    private static func parseBodyAndKludges(
        rawBody: String,
        defaultOrig: FTNAddress,
        defaultDest: FTNAddress
    ) -> ParsedBodyResult {
        let origAddr = FTNAddress(defaultOrig)
        let destAddr = FTNAddress(defaultDest)

        let normalized = rawBody
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        var areaTag: String?
        var kludges = [String]()
        var bodyLines = [String]()
        var msgId: String?
        var replyId: String?
        var originLine: String?
        var tearline: String?

        for (index, line) in rawLines.enumerated() {
            // First non-empty line `AREA:<tag>` indicates Echomail
            if index == 0 && line.uppercased().hasPrefix("AREA:") {
                let tag = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !tag.isEmpty {
                    areaTag = tag.uppercased()
                    continue
                }
            }

            // Kludge line starting with SOH (0x01)
            if line.hasPrefix("\u{01}") {
                let kludgeText = String(line.dropFirst())
                kludges.append(kludgeText)

                let upper = kludgeText.uppercased()
                if upper.hasPrefix("INTL ") {
                    let parts = kludgeText.dropFirst(5).split(whereSeparator: { $0.isWhitespace })
                    if parts.count >= 2 {
                        if let parsedDest = try? FTNAddress(address: String(parts[0])) {
                            destAddr.zone = parsedDest.zone
                            destAddr.net = parsedDest.net
                            destAddr.node = parsedDest.node
                        }
                        if let parsedOrig = try? FTNAddress(address: String(parts[1])) {
                            origAddr.zone = parsedOrig.zone
                            origAddr.net = parsedOrig.net
                            origAddr.node = parsedOrig.node
                        }
                    }
                } else if upper.hasPrefix("FMPT ") {
                    let val = kludgeText.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if let pt = Int(val), pt >= 0 && pt <= 32767 {
                        origAddr.point = pt
                    }
                } else if upper.hasPrefix("TOPT ") {
                    let val = kludgeText.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if let pt = Int(val), pt >= 0 && pt <= 32767 {
                        destAddr.point = pt
                    }
                } else if upper.hasPrefix("MSGID:") {
                    let val = kludgeText.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    msgId = val
                    // If origin address in MSGID is valid and we are in echomail, enrich zone/point
                    if let addrToken = val.split(whereSeparator: { $0.isWhitespace }).first,
                       let parsed = try? FTNAddress(address: String(addrToken)) {
                        if origAddr.point == 0 && parsed.point > 0 {
                            origAddr.point = parsed.point
                        }
                        origAddr.zone = parsed.zone
                        origAddr.net = parsed.net
                        origAddr.node = parsed.node
                        origAddr.domain = parsed.domain
                    }
                } else if upper.hasPrefix("REPLY:") {
                    replyId = kludgeText.dropFirst(6).trimmingCharacters(in: .whitespaces)
                }
                continue
            }

            // SEEN-BY lines are routing metadata at end of echomail
            if line.hasPrefix("SEEN-BY:") {
                kludges.append(line)
                continue
            }

            if line.hasPrefix("--- ") || line == "---" {
                tearline = line
            }
            if line.hasPrefix(" * Origin:") {
                originLine = line
                // Extract address from trailing "(zone:net/node[.point])" if present
                if let openParen = line.lastIndex(of: "("),
                   let closeParen = line.lastIndex(of: ")"),
                   openParen < closeParen {
                    let candidate = String(line[line.index(after: openParen)..<closeParen])
                        .trimmingCharacters(in: .whitespaces)
                    if let parsed = try? FTNAddress(address: candidate) {
                        origAddr.zone = parsed.zone
                        origAddr.net = parsed.net
                        origAddr.node = parsed.node
                        origAddr.point = parsed.point
                        origAddr.domain = parsed.domain
                    }
                }
            }

            bodyLines.append(line)
        }

        // Trim trailing empty lines caused by final \r
        while let last = bodyLines.last, last.isEmpty {
            bodyLines.removeLast()
        }

        return ParsedBodyResult(
            areaTag: areaTag,
            origAddress: origAddr,
            destAddress: destAddr,
            kludges: kludges,
            msgId: msgId,
            replyId: replyId,
            originLine: originLine,
            tearline: tearline,
            cleanBody: bodyLines.joined(separator: "\n")
        )
    }

    private static func detectCharset(inRawBody bodyBytes: Data) -> FidoCodepage? {
        // Scan ASCII kludge lines starting with 0x01 for CHRS: or CHARSET:
        var lineStart = bodyBytes.startIndex
        while lineStart < bodyBytes.endIndex {
            let lineEnd = bodyBytes[lineStart...].firstIndex(of: 0x0D) ?? bodyBytes.endIndex
            if bodyBytes[lineStart] == 0x01 {
                let kludgeSlice = bodyBytes[bodyBytes.index(after: lineStart)..<lineEnd]
                if let asciiLine = String(data: Data(kludgeSlice), encoding: .ascii) {
                    let upper = asciiLine.uppercased()
                    if upper.hasPrefix("CHRS:") {
                        let val = String(asciiLine.dropFirst(5))
                        if let cp = FidoCodepage.fromCHRS(val) { return cp }
                    } else if upper.hasPrefix("CHARSET:") {
                        let val = String(asciiLine.dropFirst(8))
                        if let cp = FidoCodepage.fromCHRS(val) { return cp }
                    }
                }
            }
            if lineEnd < bodyBytes.endIndex {
                lineStart = bodyBytes.index(after: lineEnd)
            } else {
                break
            }
        }
        return nil
    }

    // MARK: - FTS-0001 Date Formatting & Parsing

    private static let fts1Months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]

    /// Formats a Date into FTS-0001 `"DD Mon YY  HH:MM:SS"` (19 ASCII characters).
    public static func formatFTS1Date(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let comps = cal.dateComponents([.day, .month, .year, .hour, .minute, .second], from: date)
        let day = comps.day ?? 1
        let monthIdx = max(0, min(11, (comps.month ?? 1) - 1))
        let year2 = (comps.year ?? 2026) % 100
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let second = comps.second ?? 0
        return String(format: "%02d %@ %02d  %02d:%02d:%02d", day, fts1Months[monthIdx], year2, hour, minute, second)
    }

    /// Parses FTS-0001 date strings (e.g. `"29 Dec 26  09:46:00"` or `"Tue 29 Dec 26 09:46"`).
    public static func parseFTS1Date(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)

        let formats = [
            "dd MMM yy  HH:mm:ss",
            "dd MMM yy HH:mm:ss",
            "dd MMM yyyy  HH:mm:ss",
            "dd MMM yyyy HH:mm:ss",
            "EEE dd MMM yy HH:mm",
            "dd MMM yy  HH:mm"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) {
                return date
            }
        }
        return nil
    }

    /// Formats UTC timezone offset for `\x01TZUTC:` kludge (e.g. `0100`, `-0500`).
    public static func formatTZUTC(_ timeZone: TimeZone = .current) -> String {
        let seconds = timeZone.secondsFromGMT()
        let sign = seconds < 0 ? "-" : ""
        let absSec = abs(seconds)
        let hours = absSec / 3600
        let minutes = (absSec % 3600) / 60
        return String(format: "%@%02d%02d", sign, hours, minutes)
    }

    // MARK: - Binary Utilities

    private static func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) -> Date? {
        guard year >= 1970 && year <= 2200, month >= 1 && month <= 12, day >= 1 && day <= 31 else {
            return nil
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return Calendar(identifier: .gregorian).date(from: comps)
    }

    private static func readNullTerminated(_ data: Data, from cursor: inout Int) -> Data? {
        guard cursor <= data.count else { return nil }
        let startIdx = data.startIndex + cursor
        if let nulIndex = data[startIdx...].firstIndex(of: 0x00) {
            let result = data.subdata(in: startIdx..<nulIndex)
            cursor = (nulIndex - data.startIndex) + 1
            return result
        }
        return nil
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
