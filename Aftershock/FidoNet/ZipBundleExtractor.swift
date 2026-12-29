//
//  ZipBundleExtractor.swift
//  Aftershock
//
//  Extracts .pkt files from PKZIP FidoNet ARCmail bundles (.mo0..su9, .zip)
//  using Apple's Compression framework (raw DEFLATE / Stored) with CRC-32 validation.
//

import Foundation
#if canImport(Compression)
import Compression
#endif

public struct ZipBundleEntry {
    public let filename: String
    public let data: Data
}

public enum ZipBundleError: Error, LocalizedError {
    case invalidZipArchive
    case unsupportedCompressionMethod(UInt16)
    case decompressionFailed(String)
    case crcMismatch(String)
    case truncatedArchive

    public var errorDescription: String? {
        switch self {
        case .invalidZipArchive:
            return "Invalid or corrupt ZIP mail bundle"
        case .unsupportedCompressionMethod(let method):
            return "Unsupported ZIP compression method: \(method)"
        case .decompressionFailed(let name):
            return "Failed to decompress entry '\(name)'"
        case .crcMismatch(let name):
            return "CRC-32 checksum mismatch for entry '\(name)'"
        case .truncatedArchive:
            return "ZIP mail bundle is truncated"
        }
    }
}

public enum ZipBundleExtractor {

    private static let localHeaderSignature: UInt32 = 0x04034b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let eocdSignature: UInt32 = 0x06054b50

    /// Returns true if the data begins with PKZIP magic bytes (`PK\x03\x04`).
    public static func isZipData(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return readUInt32LE(data, at: 0) == localHeaderSignature
    }

    /// Returns true if the filename matches standard FidoNet ARCmail bundle extensions
    /// (`.mo0`..`.su9`, `.moa`..`.suz`, or `.zip`).
    public static func isBundleFilename(_ filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        if ext == "zip" {
            return true
        }
        if ext.count == 3 {
            let prefix = String(ext.prefix(2))
            let dayPrefixes: Set<String> = ["mo", "tu", "we", "th", "fr", "sa", "su"]
            if dayPrefixes.contains(prefix) {
                return true
            }
        }
        return false
    }

    /// Extracts all file entries from a PKZIP archive in memory.
    public static func extract(data rawData: Data) throws -> [ZipBundleEntry] {
        let data = rawData.startIndex == 0 ? rawData : Data(rawData)
        guard data.count >= 22 else {
            throw ZipBundleError.invalidZipArchive
        }

        // Locate End of Central Directory (EOCD) scanning backwards from the end (max comment 65535 bytes)
        let minOffset = max(0, data.count - 22 - 65535)
        var eocdOffset: Int?
        var pos = data.count - 22
        while pos >= minOffset {
            if readUInt32LE(data, at: pos) == eocdSignature {
                let commentLen = Int(readUInt16LE(data, at: pos + 20))
                if pos + 22 + commentLen == data.count {
                    eocdOffset = pos
                    break
                }
            }
            pos -= 1
        }

        guard let eocd = eocdOffset else {
            throw ZipBundleError.invalidZipArchive
        }

        let totalEntries = Int(readUInt16LE(data, at: eocd + 10))
        let centralDirOffset = Int(readUInt32LE(data, at: eocd + 16))
        guard centralDirOffset >= 0, centralDirOffset <= data.count else {
            throw ZipBundleError.invalidZipArchive
        }

        var entries = [ZipBundleEntry]()
        entries.reserveCapacity(min(totalEntries, 256))

        let maxUncompressedBytes = 64 * 1024 * 1024
        var cdPos = centralDirOffset
        for _ in 0..<totalEntries {
            guard cdPos >= 0, cdPos <= data.count - 46 else {
                throw ZipBundleError.truncatedArchive
            }
            guard readUInt32LE(data, at: cdPos) == centralDirSignature else {
                throw ZipBundleError.invalidZipArchive
            }

            let method = readUInt16LE(data, at: cdPos + 10)
            let expectedCRC = readUInt32LE(data, at: cdPos + 16)
            let compressedSize = Int(readUInt32LE(data, at: cdPos + 20))
            let uncompressedSize = Int(readUInt32LE(data, at: cdPos + 24))
            let nameLength = Int(readUInt16LE(data, at: cdPos + 28))
            let extraLength = Int(readUInt16LE(data, at: cdPos + 30))
            let commentLength = Int(readUInt16LE(data, at: cdPos + 32))
            let localHeaderOffset = Int(readUInt32LE(data, at: cdPos + 42))

            let entryHeaderSpan = 46 + nameLength + extraLength + commentLength
            guard entryHeaderSpan >= 46, cdPos <= data.count - entryHeaderSpan else {
                throw ZipBundleError.truncatedArchive
            }

            let nameData = data.subdata(in: (cdPos + 46)..<(cdPos + 46 + nameLength))
            let rawName = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .ascii)
                ?? "unknown.pkt"

            cdPos += entryHeaderSpan

            // Skip directories
            if rawName.hasSuffix("/") {
                continue
            }

            // Read Local File Header to locate exact payload start
            guard localHeaderOffset >= 0, localHeaderOffset <= data.count - 30 else {
                throw ZipBundleError.truncatedArchive
            }
            guard readUInt32LE(data, at: localHeaderOffset) == localHeaderSignature else {
                throw ZipBundleError.invalidZipArchive
            }

            let localNameLen = Int(readUInt16LE(data, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(data, at: localHeaderOffset + 28))
            let (payloadStart, startOverflow) = localHeaderOffset.addingReportingOverflow(30 + localNameLen + localExtraLen)
            guard !startOverflow, payloadStart >= 0, compressedSize >= 0 else {
                throw ZipBundleError.truncatedArchive
            }
            let (payloadEnd, endOverflow) = payloadStart.addingReportingOverflow(compressedSize)
            guard !endOverflow, payloadEnd >= payloadStart, payloadEnd <= data.count else {
                throw ZipBundleError.truncatedArchive
            }

            let compressedData = data.subdata(in: payloadStart..<payloadEnd)
            let fileData: Data

            switch method {
            case 0: // Stored (uncompressed)
                fileData = compressedData
            case 8: // Deflate (raw RFC 1951)
                if uncompressedSize == 0 {
                    fileData = Data()
                } else {
                    guard uncompressedSize > 0, uncompressedSize <= maxUncompressedBytes else {
                        throw ZipBundleError.decompressionFailed(rawName)
                    }
                    fileData = try inflateRaw(compressedData, expectedSize: uncompressedSize, entryName: rawName)
                }
            default:
                throw ZipBundleError.unsupportedCompressionMethod(method)
            }

            let actualCRC = FidoCrypto.crc32(fileData)
            if actualCRC != expectedCRC {
                throw ZipBundleError.crcMismatch(rawName)
            }

            // Sanitize to basename to prevent path traversal
            let safeName = (rawName as NSString).lastPathComponent
            entries.append(ZipBundleEntry(filename: safeName, data: fileData))
        }

        return entries
    }

    /// Creates a minimal Stored (method 0) PKZIP archive (useful for packing/testing).
    public static func createStoredZip(entries: [ZipBundleEntry]) -> Data {
        var archive = Data()
        var centralDir = Data()
        var offsets = [UInt32]()

        for entry in entries {
            let nameBytes = Data(entry.filename.utf8)
            let crc = FidoCrypto.crc32(entry.data)
            let size = UInt32(entry.data.count)
            offsets.append(UInt32(archive.count))

            // Local file header
            appendUInt32LE(&archive, localHeaderSignature)
            appendUInt16LE(&archive, 20) // version needed
            appendUInt16LE(&archive, 0)  // flags
            appendUInt16LE(&archive, 0)  // method 0 = stored
            appendUInt16LE(&archive, 0)  // mod time
            appendUInt16LE(&archive, 0)  // mod date
            appendUInt32LE(&archive, crc)
            appendUInt32LE(&archive, size)
            appendUInt32LE(&archive, size)
            appendUInt16LE(&archive, UInt16(nameBytes.count))
            appendUInt16LE(&archive, 0)  // extra len
            archive.append(nameBytes)
            archive.append(entry.data)

            // Central directory header
            appendUInt32LE(&centralDir, centralDirSignature)
            appendUInt16LE(&centralDir, 20) // version made by
            appendUInt16LE(&centralDir, 20) // version needed
            appendUInt16LE(&centralDir, 0)  // flags
            appendUInt16LE(&centralDir, 0)  // method 0
            appendUInt16LE(&centralDir, 0)  // mod time
            appendUInt16LE(&centralDir, 0)  // mod date
            appendUInt32LE(&centralDir, crc)
            appendUInt32LE(&centralDir, size)
            appendUInt32LE(&centralDir, size)
            appendUInt16LE(&centralDir, UInt16(nameBytes.count))
            appendUInt16LE(&centralDir, 0)  // extra len
            appendUInt16LE(&centralDir, 0)  // comment len
            appendUInt16LE(&centralDir, 0)  // disk start
            appendUInt16LE(&centralDir, 0)  // internal attrs
            appendUInt32LE(&centralDir, 0)  // external attrs
            appendUInt32LE(&centralDir, offsets.last ?? 0)
            centralDir.append(nameBytes)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDir.count)
        archive.append(centralDir)

        // End of Central Directory
        appendUInt32LE(&archive, eocdSignature)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt32LE(&archive, cdSize)
        appendUInt32LE(&archive, cdOffset)
        appendUInt16LE(&archive, 0)

        return archive
    }

    private static func inflateRaw(_ compressed: Data, expectedSize: Int, entryName: String) throws -> Data {
        #if canImport(Compression)
        let bufferSize = max(expectedSize + 64, 64)
        var dstBuffer = Data(count: bufferSize)
        let decodedCount: Int = compressed.withUnsafeBytes { srcRaw in
            guard let srcPtr = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return 0
            }
            return dstBuffer.withUnsafeMutableBytes { dstRaw in
                guard let dstPtr = dstRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_decode_buffer(
                    dstPtr,
                    bufferSize,
                    srcPtr,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedCount == expectedSize else {
            throw ZipBundleError.decompressionFailed(entryName)
        }
        return dstBuffer.prefix(decodedCount)
        #else
        throw ZipBundleError.unsupportedCompressionMethod(8)
        #endif
    }

    // MARK: - Little-Endian Binary Helpers

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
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
