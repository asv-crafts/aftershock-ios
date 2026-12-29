//
//  BinkpFrame.swift
//  Aftershock
//
//  FSP-1011 Binkp frame definitions, binary encoding/decoding, and file-command argument parsing.
//

import Foundation

public enum BinkpCommand: UInt8, CustomStringConvertible {
    case mNul  = 0  // Informational message (SYS, ZYZ, LOC, NDL, TIME, VER, OPT)
    case mAdr  = 1  // FTN address list
    case mPwd  = 2  // Password or CRAM-MD5 digest
    case mFile = 3  // File transfer start: <name> <size> <mtime> <offset>
    case mOk   = 4  // Auth accepted
    case mEob  = 5  // End of batch
    case mGot  = 6  // File received successfully: <name> <size> <mtime>
    case mErr  = 7  // Fatal error
    case mBsy  = 8  // Temporary busy error
    case mGet  = 9  // Request file from offset: <name> <size> <mtime> <offset>
    case mSkip = 10 // Non-destructive skip: <name> <size> <mtime>

    public var description: String {
        switch self {
        case .mNul:  return "M_NUL"
        case .mAdr:  return "M_ADR"
        case .mPwd:  return "M_PWD"
        case .mFile: return "M_FILE"
        case .mOk:   return "M_OK"
        case .mEob:  return "M_EOB"
        case .mGot:  return "M_GOT"
        case .mErr:  return "M_ERR"
        case .mBsy:  return "M_BSY"
        case .mGet:  return "M_GET"
        case .mSkip: return "M_SKIP"
        }
    }
}

public enum BinkpFrame: Equatable {
    case command(BinkpCommand, String)
    case data(Data)

    public static let maxPayloadSize = 32767

    /// Encodes frame into FSP-1011 wire format: 2-byte big-endian header + payload.
    public func encode() -> Data {
        switch self {
        case .command(let cmd, let args):
            let argBytes = Data(args.utf8.prefix(BinkpFrame.maxPayloadSize - 1))
            let payloadLen = UInt16(1 + argBytes.count)
            let header = UInt16(0x8000) | (payloadLen & 0x7FFF)
            var out = Data(capacity: 2 + Int(payloadLen))
            out.append(UInt8((header >> 8) & 0xFF))
            out.append(UInt8(header & 0xFF))
            out.append(cmd.rawValue)
            out.append(argBytes)
            return out

        case .data(let payload):
            let chunk = payload.count > BinkpFrame.maxPayloadSize ? payload.prefix(BinkpFrame.maxPayloadSize) : payload
            let payloadLen = UInt16(chunk.count) & 0x7FFF
            var out = Data(capacity: 2 + chunk.count)
            out.append(UInt8((payloadLen >> 8) & 0xFF))
            out.append(UInt8(payloadLen & 0xFF))
            out.append(chunk)
            return out
        }
    }

    /// Parses a 2-byte big-endian Binkp frame header into `(isCommand, payloadLength)`.
    public static func decodeHeader(_ headerBytes: Data) -> (isCommand: Bool, length: Int)? {
        guard headerBytes.count >= 2 else { return nil }
        let b0 = UInt16(headerBytes[headerBytes.startIndex])
        let b1 = UInt16(headerBytes[headerBytes.startIndex + 1])
        let word = (b0 << 8) | b1
        let isCommand = (word & 0x8000) != 0
        let length = Int(word & 0x7FFF)
        return (isCommand, length)
    }

    /// Decodes payload bytes into a `BinkpFrame`.
    public static func decode(isCommand: Bool, payload: Data) -> BinkpFrame? {
        if !isCommand {
            return .data(payload)
        }
        guard !payload.isEmpty else { return nil }
        let cmdByte = payload[payload.startIndex]
        guard let cmd = BinkpCommand(rawValue: cmdByte) else {
            return nil
        }
        let argSlice = payload.dropFirst()
        // Strip optional trailing NUL byte(s) per FSP-1011
        var trimmed = argSlice
        while let last = trimmed.last, last == 0x00 {
            trimmed = trimmed.dropLast()
        }
        let args = String(data: Data(trimmed), encoding: .utf8)
            ?? String(data: Data(trimmed), encoding: .isoLatin1)
            ?? ""
        return .command(cmd, args)
    }
}

/// Parsed file arguments used by `M_FILE`, `M_GOT`, `M_GET`, and `M_SKIP`.
public struct BinkpFileInfo: Equatable {
    public let filename: String
    public let size: Int64
    public let timestamp: Int64
    public let offset: Int64?

    public init(filename: String, size: Int64, timestamp: Int64, offset: Int64? = nil) {
        self.filename = filename
        self.size = size
        self.timestamp = timestamp
        self.offset = offset
    }

    /// Parses `<filename> <size> <timestamp> [<offset>]` with FSP-1011 `\xHH` unescaping.
    public static func parse(_ argumentString: String) -> BinkpFileInfo? {
        let tokens = argumentString.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard tokens.count >= 3,
              let size = Int64(tokens[1]),
              size >= 0,
              let ts = Int64(tokens[2]) else {
            return nil
        }
        let name = unescapeFilename(String(tokens[0]))
        let offset = tokens.count >= 4 ? Int64(tokens[3]) : nil
        return BinkpFileInfo(filename: name, size: size, timestamp: ts, offset: offset)
    }

    /// Formats as `<escaped_filename> <size> <timestamp>` (or with `<offset>` if `includeOffset` is true).
    public func formatArgument(includeOffset: Bool) -> String {
        let escaped = BinkpFileInfo.escapeFilename(filename)
        if includeOffset {
            return "\(escaped) \(size) \(timestamp) \(offset ?? 0)"
        }
        return "\(escaped) \(size) \(timestamp)"
    }

    /// Escapes non-printable characters, spaces, and backslashes as `\xHH` per FSP-1011.
    public static func escapeFilename(_ name: String) -> String {
        var out = ""
        for byte in name.utf8 {
            if byte <= 0x20 || byte >= 0x7F || byte == 0x5C {
                out += String(format: "\\x%02x", byte)
            } else {
                out.append(Character(UnicodeScalar(byte)))
            }
        }
        return out
    }

    /// Unescapes `\xHH` sequences in FSP-1011 filenames.
    public static func unescapeFilename(_ escaped: String) -> String {
        let bytes = Array(escaped.utf8)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x5C && i + 3 < bytes.count && (bytes[i + 1] == 0x78 || bytes[i + 1] == 0x58) {
                let hexStr = String(bytes: [bytes[i + 2], bytes[i + 3]], encoding: .ascii) ?? ""
                if let decoded = UInt8(hexStr, radix: 16) {
                    out.append(decoded)
                    i += 4
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(bytes: out, encoding: .utf8) ?? escaped
    }
}
