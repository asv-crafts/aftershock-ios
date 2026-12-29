//
//  MD5.swift
//  Aftershock
//
//  Pure-Swift RFC 1321 MD5, RFC 2104 HMAC-MD5 (for Binkp CRAM-MD5 auth),
//  and IEEE 802.3 CRC-32 (for ZIP bundle verification).
//

import Foundation

public enum FidoCrypto {

    private static let md5Shifts: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
    ]

    private static let md5Table: [UInt32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
        0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
        0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
        0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
        0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
        0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
        0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
        0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
        0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391
    ]

    /// Computes raw 16-byte MD5 digest (RFC 1321).
    public static func md5(_ data: Data) -> Data {
        var message = [UInt8](data)
        let originalBitLength = UInt64(message.count) &* 8

        message.append(0x80)
        while message.count % 64 != 56 {
            message.append(0x00)
        }
        for i in 0..<8 {
            message.append(UInt8((originalBitLength >> (UInt64(i) * 8)) & 0xFF))
        }

        var a0: UInt32 = 0x67452301
        var b0: UInt32 = 0xefcdab89
        var c0: UInt32 = 0x98badcfe
        var d0: UInt32 = 0x10325476

        var chunkOffset = 0
        while chunkOffset < message.count {
            var m = [UInt32](repeating: 0, count: 16)
            for j in 0..<16 {
                let idx = chunkOffset + j * 4
                m[j] = UInt32(message[idx])
                    | (UInt32(message[idx + 1]) << 8)
                    | (UInt32(message[idx + 2]) << 16)
                    | (UInt32(message[idx + 3]) << 24)
            }

            var a = a0
            var b = b0
            var c = c0
            var d = d0

            for i in 0..<64 {
                let f: UInt32
                let g: Int
                if i < 16 {
                    f = (b & c) | ((~b) & d)
                    g = i
                } else if i < 32 {
                    f = (d & b) | ((~d) & c)
                    g = (5 * i + 1) % 16
                } else if i < 48 {
                    f = b ^ c ^ d
                    g = (3 * i + 5) % 16
                } else {
                    f = c ^ (b | (~d))
                    g = (7 * i) % 16
                }

                let temp = d
                d = c
                c = b
                let sum = a &+ f &+ md5Table[i] &+ m[g]
                let shift = md5Shifts[i]
                let rotated = (sum << shift) | (sum >> (32 - shift))
                b = b &+ rotated
                a = temp
            }

            a0 = a0 &+ a
            b0 = b0 &+ b
            c0 = c0 &+ c
            d0 = d0 &+ d

            chunkOffset += 64
        }

        var result = [UInt8](repeating: 0, count: 16)
        let words = [a0, b0, c0, d0]
        for (wIdx, word) in words.enumerated() {
            result[wIdx * 4 + 0] = UInt8(word & 0xFF)
            result[wIdx * 4 + 1] = UInt8((word >> 8) & 0xFF)
            result[wIdx * 4 + 2] = UInt8((word >> 16) & 0xFF)
            result[wIdx * 4 + 3] = UInt8((word >> 24) & 0xFF)
        }
        return Data(result)
    }

    /// Computes RFC 2104 HMAC-MD5 digest.
    public static func hmacMD5(key: Data, message: Data) -> Data {
        let blockSize = 64
        var keyBytes = [UInt8](key.count > blockSize ? md5(key) : key)
        if keyBytes.count < blockSize {
            keyBytes.append(contentsOf: [UInt8](repeating: 0, count: blockSize - keyBytes.count))
        }

        var oKeyPad = [UInt8](repeating: 0x5c, count: blockSize)
        var iKeyPad = [UInt8](repeating: 0x36, count: blockSize)
        for i in 0..<blockSize {
            oKeyPad[i] ^= keyBytes[i]
            iKeyPad[i] ^= keyBytes[i]
        }

        var inner = Data(iKeyPad)
        inner.append(message)
        let innerHash = md5(inner)

        var outer = Data(oKeyPad)
        outer.append(innerHash)
        return md5(outer)
    }

    /// Computes Binkp CRAM-MD5 response string (`CRAM-MD5-<hex>`), given the hex challenge
    /// advertised in remote's `M_NUL OPT CRAM-MD5-<hex>` and the shared password.
    public static func binkpCramMD5Response(challengeHex: String, password: String) -> String? {
        guard let challengeData = decodeHex(challengeHex), !challengeData.isEmpty else {
            return nil
        }
        let keyData = Data(password.utf8)
        let digest = hmacMD5(key: keyData, message: challengeData)
        return "CRAM-MD5-" + encodeHex(digest)
    }

    /// Encodes bytes as lowercase hexadecimal string.
    public static func encodeHex(_ data: Data) -> String {
        let hexChars: [Character] = Array("0123456789abcdef")
        var result = ""
        result.reserveCapacity(data.count * 2)
        for byte in data {
            result.append(hexChars[Int(byte >> 4)])
            result.append(hexChars[Int(byte & 0x0F)])
        }
        return result
    }

    /// Decodes a hexadecimal string into raw bytes.
    public static func decodeHex(_ hex: String) -> Data? {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let nextIndex = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<nextIndex], radix: 16) else {
                return nil
            }
            bytes.append(byte)
            index = nextIndex
        }
        return Data(bytes)
    }

    private static let crc32Table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var crc = UInt32(i)
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = 0xEDB88320 ^ (crc >> 1)
                } else {
                    crc >>= 1
                }
            }
            table[i] = crc
        }
        return table
    }()

    /// Computes IEEE 802.3 CRC-32 checksum.
    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}
