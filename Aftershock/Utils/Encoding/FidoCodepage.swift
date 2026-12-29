//
//  FidoCodepage.swift
//  Aftershock
//
//  FidoNet codepage encoder/decoder supporting CP437, CP866, CP850, CP1251,
//  CP1252/LATIN-1, KOI8-R, UTF-8, and ASCII, including CHRS kludge parsing
//  and CP866 Russian 'Н' (0x8D) soft-CR safety replacement.
//

import Foundation

public enum FidoCodepage: String, CaseIterable {
    case cp437 = "CP437"
    case cp866 = "CP866"
    case cp850 = "CP850"
    case cp1251 = "CP1251"
    case latin1 = "LATIN-1"
    case koi8r = "KOI8-R"
    case utf8 = "UTF-8"
    case ascii = "ASCII"

    /// Resolves user setting string ("auto", "CP437", "CP866", etc.) to a concrete codepage.
    public static func resolve(setting: String) -> FidoCodepage {
        let normalized = setting.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if normalized == "AUTO" || normalized.isEmpty {
            let lang = Locale.preferredLanguages.first?.lowercased() ?? "en"
            if lang.hasPrefix("ru") || lang.hasPrefix("uk") || lang.hasPrefix("be") {
                return .cp866
            }
            return .cp437
        }
        return fromCHRS(normalized) ?? .cp437
    }

    /// Parses a FidoNet `CHRS:` / `CHARSET:` kludge value (e.g., `CP866 2`, `IBMPC 2`, `UTF-8 4`, `LATIN-1 2`).
    public static func fromCHRS(_ value: String) -> FidoCodepage? {
        let token = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map { String($0).uppercased() } ?? ""

        switch token {
        case "CP866", "866", "IBMPC", "+7_FIDO", "FIDO", "ALT", "RUS", "DOS":
            return .cp866
        case "CP437", "437", "PC-8", "IBM437":
            return .cp437
        case "CP850", "850", "IBM850":
            return .cp850
        case "CP1251", "1251", "WINDOWS-1251", "WIN-1251":
            return .cp1251
        case "LATIN-1", "LATIN1", "ISO-8859-1", "CP1252", "1252", "WINDOWS-1252":
            return .latin1
        case "KOI8-R", "KOI8R", "KOI8":
            return .koi8r
        case "UTF-8", "UTF8":
            return .utf8
        case "ASCII", "US-ASCII":
            return .ascii
        default:
            return nil
        }
    }

    /// Value written into outbound `\x01CHRS:` kludge line (FSP-1013).
    public var chrsKludgeValue: String {
        switch self {
        case .cp437: return "CP437 2"
        case .cp866: return "CP866 2"
        case .cp850: return "CP850 2"
        case .cp1251: return "CP1251 2"
        case .latin1: return "LATIN-1 2"
        case .koi8r: return "KOI8-R 2"
        case .utf8: return "UTF-8 4"
        case .ascii: return "ASCII 2"
        }
    }

    /// Decodes raw bytes into a Swift String using this codepage.
    public func decode(_ data: Data) -> String {
        switch self {
        case .utf8:
            if let str = String(data: data, encoding: .utf8) {
                return str
            }
            return FidoCodepage.cp437.decode(data)
        case .ascii:
            return String(bytes: data, encoding: .ascii) ?? FidoCodepage.decodeTable(data, table: FidoCodepage.cp437High)
        case .latin1:
            return String(bytes: data, encoding: .isoLatin1) ?? ""
        case .cp437:
            return FidoCodepage.decodeTable(data, table: FidoCodepage.cp437High)
        case .cp866:
            return FidoCodepage.decodeTable(data, table: FidoCodepage.cp866High)
        case .cp850:
            return FidoCodepage.decodeTable(data, table: FidoCodepage.cp850High)
        case .cp1251:
            return FidoCodepage.decodeTable(data, table: FidoCodepage.cp1251High)
        case .koi8r:
            return FidoCodepage.decodeTable(data, table: FidoCodepage.koi8rHigh)
        }
    }

    /// Encodes a Swift String into raw bytes using this codepage.
    /// When `replaceRussianN` is true and encoding as CP866, Cyrillic capital 'Н' (U+041D, 0x8D)
    /// is replaced with Latin 'H' (0x48) to prevent soft-CR (0x8D) stripping by legacy FidoNet tossers.
    public func encode(_ string: String, replaceRussianN: Bool = false) -> Data {
        switch self {
        case .utf8:
            return Data(string.utf8)
        case .ascii:
            var bytes = [UInt8]()
            bytes.reserveCapacity(string.count)
            for scalar in string.unicodeScalars {
                bytes.append(scalar.value < 128 ? UInt8(scalar.value) : 0x3F)
            }
            return Data(bytes)
        case .latin1:
            var bytes = [UInt8]()
            bytes.reserveCapacity(string.count)
            for scalar in string.unicodeScalars {
                bytes.append(scalar.value < 256 ? UInt8(scalar.value) : 0x3F)
            }
            return Data(bytes)
        case .cp437:
            return FidoCodepage.encodeTable(string, reverseMap: FidoCodepage.cp437Reverse, replaceRussianN: false)
        case .cp866:
            return FidoCodepage.encodeTable(string, reverseMap: FidoCodepage.cp866Reverse, replaceRussianN: replaceRussianN)
        case .cp850:
            return FidoCodepage.encodeTable(string, reverseMap: FidoCodepage.cp850Reverse, replaceRussianN: false)
        case .cp1251:
            return FidoCodepage.encodeTable(string, reverseMap: FidoCodepage.cp1251Reverse, replaceRussianN: false)
        case .koi8r:
            return FidoCodepage.encodeTable(string, reverseMap: FidoCodepage.koi8rReverse, replaceRussianN: false)
        }
    }

    // MARK: - Table Helpers

    private static func decodeTable(_ data: Data, table: [UInt16]) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(data.count)
        for byte in data {
            if byte < 0x80 {
                scalars.append(UnicodeScalar(byte))
            } else {
                let codePoint = table[Int(byte - 0x80)]
                if let scalar = UnicodeScalar(codePoint) {
                    scalars.append(scalar)
                } else {
                    scalars.append(UnicodeScalar(0x3F))
                }
            }
        }
        return String(scalars)
    }

    private static func buildReverseMap(_ highTable: [UInt16]) -> [UInt32: UInt8] {
        var map = [UInt32: UInt8]()
        map.reserveCapacity(128)
        for (idx, codePoint) in highTable.enumerated() {
            let key = UInt32(codePoint)
            if map[key] == nil {
                map[key] = UInt8(0x80 + idx)
            }
        }
        return map
    }

    private static func encodeTable(_ string: String, reverseMap: [UInt32: UInt8], replaceRussianN: Bool) -> Data {
        var bytes = [UInt8]()
        bytes.reserveCapacity(string.count)
        for scalar in string.unicodeScalars {
            let v = scalar.value
            if replaceRussianN && v == 0x041D { // Cyrillic capital 'Н' -> Latin 'H'
                bytes.append(0x48)
            } else if v < 0x80 {
                bytes.append(UInt8(v))
            } else if let mapped = reverseMap[v] {
                bytes.append(mapped)
            } else {
                bytes.append(0x3F) // '?'
            }
        }
        return Data(bytes)
    }

    // MARK: - High-Byte (0x80..0xFF) Unicode Mapping Tables

    /// CP437 (DOS US / Western Europe) 0x80..0xFF
    private static let cp437High: [UInt16] = [
        0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7,
        0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
        0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9,
        0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192,
        0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA,
        0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
        0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556,
        0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
        0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F,
        0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
        0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B,
        0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
        0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4,
        0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229,
        0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248,
        0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0
    ]

    /// CP866 (DOS Cyrillic / FidoNet Russia) 0x80..0xFF
    private static let cp866High: [UInt16] = [
        0x0410, 0x0411, 0x0412, 0x0413, 0x0414, 0x0415, 0x0416, 0x0417,
        0x0418, 0x0419, 0x041A, 0x041B, 0x041C, 0x041D, 0x041E, 0x041F,
        0x0420, 0x0421, 0x0422, 0x0423, 0x0424, 0x0425, 0x0426, 0x0427,
        0x0428, 0x0429, 0x042A, 0x042B, 0x042C, 0x042D, 0x042E, 0x042F,
        0x0430, 0x0431, 0x0432, 0x0433, 0x0434, 0x0435, 0x0436, 0x0437,
        0x0438, 0x0439, 0x043A, 0x043B, 0x043C, 0x043D, 0x043E, 0x043F,
        0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556,
        0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
        0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F,
        0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
        0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B,
        0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
        0x0440, 0x0441, 0x0442, 0x0443, 0x0444, 0x0445, 0x0446, 0x0447,
        0x0448, 0x0449, 0x044A, 0x044B, 0x044C, 0x044D, 0x044E, 0x044F,
        0x0401, 0x0451, 0x0404, 0x0454, 0x0407, 0x0457, 0x040E, 0x045E,
        0x00B0, 0x2219, 0x00B7, 0x221A, 0x2116, 0x00A4, 0x25A0, 0x00A0
    ]

    /// CP850 (DOS Multilingual Latin-1) 0x80..0xFF
    private static let cp850High: [UInt16] = [
        0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7,
        0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
        0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9,
        0x00FF, 0x00D6, 0x00DC, 0x00F8, 0x00A3, 0x00D8, 0x00D7, 0x0192,
        0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA,
        0x00BF, 0x00AE, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
        0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x00C1, 0x00C2, 0x00C0,
        0x00A9, 0x2563, 0x2551, 0x2557, 0x255D, 0x00A2, 0x00A5, 0x2510,
        0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x00E3, 0x00C3,
        0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x00A4,
        0x00F0, 0x00D0, 0x00CA, 0x00CB, 0x00C8, 0x0131, 0x00CD, 0x00CE,
        0x00CF, 0x2518, 0x250C, 0x2588, 0x2584, 0x00A6, 0x00CC, 0x2580,
        0x00D3, 0x00DF, 0x00D4, 0x00D2, 0x00F5, 0x00D5, 0x00B5, 0x00FE,
        0x00DE, 0x00DA, 0x00DB, 0x00D9, 0x00FD, 0x00DD, 0x00AF, 0x00B4,
        0x00AD, 0x00B1, 0x2017, 0x00BE, 0x00B6, 0x00A7, 0x00F7, 0x00B8,
        0x00B0, 0x00A8, 0x00B7, 0x00B9, 0x00B3, 0x00B2, 0x25A0, 0x00A0
    ]

    /// CP1251 (Windows Cyrillic) 0x80..0xFF
    private static let cp1251High: [UInt16] = [
        0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021,
        0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
        0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
        0x003F, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
        0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
        0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
        0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
        0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
        0x0410, 0x0411, 0x0412, 0x0413, 0x0414, 0x0415, 0x0416, 0x0417,
        0x0418, 0x0419, 0x041A, 0x041B, 0x041C, 0x041D, 0x041E, 0x041F,
        0x0420, 0x0421, 0x0422, 0x0423, 0x0424, 0x0425, 0x0426, 0x0427,
        0x0428, 0x0429, 0x042A, 0x042B, 0x042C, 0x042D, 0x042E, 0x042F,
        0x0430, 0x0431, 0x0432, 0x0433, 0x0434, 0x0435, 0x0436, 0x0437,
        0x0438, 0x0439, 0x043A, 0x043B, 0x043C, 0x043D, 0x043E, 0x043F,
        0x0440, 0x0441, 0x0442, 0x0443, 0x0444, 0x0445, 0x0446, 0x0447,
        0x0448, 0x0449, 0x044A, 0x044B, 0x044C, 0x044D, 0x044E, 0x044F
    ]

    /// KOI8-R 0x80..0xFF
    private static let koi8rHigh: [UInt16] = [
        0x2500, 0x2502, 0x250C, 0x2510, 0x2514, 0x2518, 0x251C, 0x2524,
        0x252C, 0x2534, 0x253C, 0x2580, 0x2584, 0x2588, 0x258C, 0x2590,
        0x2591, 0x2592, 0x2593, 0x2320, 0x25A0, 0x2219, 0x221A, 0x2248,
        0x2264, 0x2265, 0x00A0, 0x2321, 0x00B0, 0x00B2, 0x00B7, 0x00F7,
        0x2550, 0x2551, 0x2552, 0x0451, 0x2553, 0x2554, 0x2555, 0x2556,
        0x2557, 0x2558, 0x2559, 0x255A, 0x255B, 0x255C, 0x255D, 0x255E,
        0x255F, 0x2560, 0x2561, 0x0401, 0x2562, 0x2563, 0x2564, 0x2565,
        0x2566, 0x2567, 0x2568, 0x2569, 0x256A, 0x256B, 0x256C, 0x00A9,
        0x044E, 0x0430, 0x0431, 0x0446, 0x0434, 0x0435, 0x0444, 0x0433,
        0x0445, 0x0438, 0x0439, 0x043A, 0x043B, 0x043C, 0x043D, 0x043E,
        0x043F, 0x044F, 0x0440, 0x0441, 0x0442, 0x0443, 0x0436, 0x0432,
        0x044C, 0x044B, 0x0437, 0x0448, 0x044D, 0x0449, 0x0447, 0x044A,
        0x042E, 0x0410, 0x0411, 0x0426, 0x0414, 0x0415, 0x0424, 0x0413,
        0x0425, 0x0418, 0x0419, 0x041A, 0x041B, 0x041C, 0x041D, 0x041E,
        0x041F, 0x042F, 0x0420, 0x0421, 0x0422, 0x0423, 0x0416, 0x0412,
        0x042C, 0x042B, 0x0417, 0x0428, 0x042D, 0x0429, 0x0427, 0x042A
    ]

    private static let cp437Reverse = buildReverseMap(cp437High)
    private static let cp866Reverse = buildReverseMap(cp866High)
    private static let cp850Reverse = buildReverseMap(cp850High)
    private static let cp1251Reverse = buildReverseMap(cp1251High)
    private static let koi8rReverse = buildReverseMap(koi8rHigh)
}
