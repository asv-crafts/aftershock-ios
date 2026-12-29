//
//  BinkpClient.swift
//  Aftershock
//
//  Full-duplex FSP-1011 Binkp/1.1 (with Binkp/1.0 fallback) client for polling binkd servers.
//  Supports CRAM-MD5 and plain-text authentication, outbound packet upload with M_GOT/M_SKIP/M_GET,
//  and inbound packet / ARCmail bundle download.
//

import Foundation

public enum BinkpSessionError: Error, LocalizedError {
    case missingLocalAddress
    case remoteError(String)
    case remoteBusy(String)
    case authenticationFailed(String)
    case unexpectedFrame(String)
    case fileIOError(String)

    public var errorDescription: String? {
        switch self {
        case .missingLocalAddress:
            return "No local FidoNet address configured"
        case .remoteError(let msg):
            return "Remote error (M_ERR): \(msg)"
        case .remoteBusy(let msg):
            return "Remote busy (M_BSY): \(msg)"
        case .authenticationFailed(let msg):
            return "Authentication failed: \(msg)"
        case .unexpectedFrame(let msg):
            return "Unexpected Binkp frame: \(msg)"
        case .fileIOError(let msg):
            return "File error: \(msg)"
        }
    }
}

public struct BinkpSessionResult {
    public var remoteSystemName: String = ""
    public var remoteSysop: String = ""
    public var remoteLocation: String = ""
    public var remoteVersion: String = ""
    public var remoteAddresses: [String] = []
    public var isSecure: Bool = false
    public var usedCramMD5: Bool = false
    public var sentFiles: [String] = []
    public var receivedFiles: [URL] = []
    public var bytesSent: Int64 = 0
    public var bytesReceived: Int64 = 0
    public var duration: TimeInterval = 0
}

public final class BinkpClient {

    private static let sendChunkSize = 16384

    private let settings: InstanceSettings
    private let storage: MailStorage
    private let transport: BinkpTransport
    private let logger: (String) -> Void

    public init(
        settings: InstanceSettings,
        storage: MailStorage = .shared,
        transport: BinkpTransport = BinkpTCPSocket(),
        logger: @escaping (String) -> Void = { Logger.instance.log(message: $0) }
    ) {
        self.settings = settings
        self.storage = storage
        self.transport = transport
        self.logger = logger
    }

    public func cancel() {
        transport.cancel()
    }

    /// Executes a complete Binkp polling session against the configured boss/uplink node.
    public func poll() throws -> BinkpSessionResult {
        guard !settings.ftnAddresses.isEmpty else {
            throw BinkpSessionError.missingLocalAddress
        }

        let startTime = Date()
        let timeout = TimeInterval(settings.connectionTimeout)
        var result = BinkpSessionResult()

        logger("Binkp: connecting to \(settings.uplinkInetAddress):\(settings.uplinkInetPort) (boss \(settings.uplinkFtnAddress.string4D))...")
        try transport.connect(host: settings.uplinkInetAddress, port: settings.uplinkInetPort, timeout: timeout)
        defer { transport.close() }
        logger("Binkp: TCP connection established")

        // 1. Send our station metadata and M_ADR
        try sendLocalIntroduction(timeout: timeout)

        // 2. Receive remote M_NUL lines and M_ADR
        var cramChallengeHex: String?
        var remoteIsBinkp11 = false
        var gotRemoteAdr = false

        while !gotRemoteAdr {
            let frame = try transport.readFrame(timeout: timeout)
            switch frame {
            case .command(.mNul, let info):
                handleRemoteNul(info, result: &result, cramChallengeHex: &cramChallengeHex, remoteIsBinkp11: &remoteIsBinkp11)
            case .command(.mAdr, let adrLine):
                result.remoteAddresses = adrLine.split(whereSeparator: { $0.isWhitespace }).map { String($0) }
                logger("Binkp: remote ADR: \(adrLine)")
                verifyRemoteBossAddress(result.remoteAddresses)
                gotRemoteAdr = true
            case .command(.mErr, let msg):
                throw BinkpSessionError.remoteError(msg)
            case .command(.mBsy, let msg):
                throw BinkpSessionError.remoteBusy(msg)
            default:
                logger("Binkp: ignoring pre-ADR frame \(frame)")
            }
        }

        // 3. Authenticate with M_PWD (CRAM-MD5 if offered and enabled, else plain password)
        let pwd = settings.uplinkPassword
        if settings.useCramMD5,
           let challenge = cramChallengeHex,
           !pwd.isEmpty,
           pwd != "-",
           let cramResponse = FidoCrypto.binkpCramMD5Response(challengeHex: challenge, password: pwd) {
            result.usedCramMD5 = true
            logger("Binkp: authenticating via CRAM-MD5")
            try transport.writeFrame(.command(.mPwd, cramResponse), timeout: timeout)
        } else {
            let plainPwd = pwd.isEmpty ? "-" : pwd
            logger("Binkp: authenticating (\(plainPwd == "-" ? "unprotected" : "plain password"))")
            try transport.writeFrame(.command(.mPwd, plainPwd), timeout: timeout)
        }

        // 4. Wait for M_OK
        var authenticated = false
        while !authenticated {
            let frame = try transport.readFrame(timeout: timeout)
            switch frame {
            case .command(.mOk, let okMsg):
                let trimmed = okMsg.trimmingCharacters(in: .whitespacesAndNewlines)
                result.isSecure = trimmed.lowercased().contains("secure") && !trimmed.lowercased().contains("non-secure")
                logger("Binkp: authenticated (\(trimmed.isEmpty ? "ok" : trimmed))")
                authenticated = true
            case .command(.mNul, let info):
                handleRemoteNul(info, result: &result, cramChallengeHex: &cramChallengeHex, remoteIsBinkp11: &remoteIsBinkp11)
            case .command(.mErr, let msg):
                throw BinkpSessionError.authenticationFailed(msg)
            case .command(.mBsy, let msg):
                throw BinkpSessionError.remoteBusy(msg)
            default:
                throw BinkpSessionError.unexpectedFrame("\(frame)")
            }
        }

        // 5. File Transfer Phase (Full-duplex / interleaved send & receive)
        try runTransferPhase(timeout: timeout, remoteIsBinkp11: remoteIsBinkp11, result: &result)

        result.duration = Date().timeIntervalSince(startTime)
        logger(String(
            format: "Binkp: session complete in %.1fs (sent: %d file(s) / %lld B, recv: %d file(s) / %lld B)",
            result.duration,
            result.sentFiles.count,
            result.bytesSent,
            result.receivedFiles.count,
            result.bytesReceived
        ))
        return result
    }

    // MARK: - Handshake Helpers

    private func sendLocalIntroduction(timeout: TimeInterval) throws {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2"
        let rfcDate = BinkpClient.formatBinkpTime(Date())

        try transport.writeFrame(.command(.mNul, "SYS \(settings.stationName)"), timeout: timeout)
        try transport.writeFrame(.command(.mNul, "ZYZ \(settings.sysopName)"), timeout: timeout)
        try transport.writeFrame(.command(.mNul, "LOC \(settings.location)"), timeout: timeout)
        try transport.writeFrame(.command(.mNul, "NDL \(settings.effectiveNodelistAttributes)"), timeout: timeout)
        try transport.writeFrame(.command(.mNul, "TIME \(rfcDate)"), timeout: timeout)
        try transport.writeFrame(.command(.mNul, "VER AfterShock-iOS/\(version) binkp/1.1"), timeout: timeout)

        let addrList = settings.ftnAddresses.map { $0.string5D }.joined(separator: " ")
        logger("Binkp: sending ADR \(addrList)")
        try transport.writeFrame(.command(.mAdr, addrList), timeout: timeout)
    }

    private func handleRemoteNul(
        _ info: String,
        result: inout BinkpSessionResult,
        cramChallengeHex: inout String?,
        remoteIsBinkp11: inout Bool
    ) {
        let trimmed = info.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("SYS ") {
            result.remoteSystemName = String(trimmed.dropFirst(4))
            logger("Binkp: remote SYS: \(result.remoteSystemName)")
        } else if trimmed.hasPrefix("ZYZ ") {
            result.remoteSysop = String(trimmed.dropFirst(4))
            logger("Binkp: remote ZYZ: \(result.remoteSysop)")
        } else if trimmed.hasPrefix("LOC ") {
            result.remoteLocation = String(trimmed.dropFirst(4))
            logger("Binkp: remote LOC: \(result.remoteLocation)")
        } else if trimmed.hasPrefix("VER ") {
            result.remoteVersion = String(trimmed.dropFirst(4))
            if result.remoteVersion.lowercased().contains("binkp/1.1") {
                remoteIsBinkp11 = true
            }
            logger("Binkp: remote VER: \(result.remoteVersion)")
        } else if trimmed.hasPrefix("OPT ") {
            let optTokens = trimmed.dropFirst(4).split(whereSeparator: { $0.isWhitespace })
            for token in optTokens {
                let s = String(token)
                if s.hasPrefix("CRAM-MD5-") {
                    cramChallengeHex = String(s.dropFirst("CRAM-MD5-".count))
                }
            }
            logger("Binkp: remote OPT: \(trimmed.dropFirst(4))")
        } else if !trimmed.isEmpty {
            logger("Binkp: remote NUL: \(trimmed)")
        }
    }

    private func verifyRemoteBossAddress(_ remoteAddrs: [String]) {
        let expected = settings.uplinkFtnAddress
        let matched = remoteAddrs.contains { raw in
            guard let parsed = try? FTNAddress(address: raw) else { return false }
            return parsed.matches4D(expected)
        }
        if !matched && !remoteAddrs.isEmpty {
            logger("Binkp: warning — expected boss \(expected.string4D), remote presented \(remoteAddrs.joined(separator: " "))")
        }
    }

    // MARK: - Transfer State Machine

    private struct OutboundTransfer {
        let url: URL
        let info: BinkpFileInfo
        let data: Data
        var offset: Int
        var headerSent: Bool
        var dataCompleted: Bool
    }

    private class InboundTransfer {
        let info: BinkpFileInfo
        let tempURL: URL
        private let handle: FileHandle
        private var isClosed = false
        var bytesWritten: Int64 = 0

        init(info: BinkpFileInfo, tempURL: URL, handle: FileHandle) {
            self.info = info
            self.tempURL = tempURL
            self.handle = handle
        }

        func write(_ data: Data) throws {
            guard !isClosed else {
                throw BinkpSessionError.fileIOError("Temporary file handle already closed for \(info.filename)")
            }
            if #available(iOS 13.4, *) {
                try handle.write(contentsOf: data)
            } else {
                handle.write(data)
            }
        }

        func closeSafely() {
            guard !isClosed else { return }
            isClosed = true
            if #available(iOS 13.0, *) {
                try? handle.close()
            } else {
                handle.closeFile()
            }
        }

        deinit {
            closeSafely()
        }
    }

    private func runTransferPhase(
        timeout: TimeInterval,
        remoteIsBinkp11: Bool,
        result: inout BinkpSessionResult
    ) throws {
        var outboundQueue = storage.listOutboundFiles()
        var activeOutbound: OutboundTransfer?
        var activeInbound: InboundTransfer?

        var localEOBSent = false
        var remoteEOBCount = 0
        var localEOBCount = 0

        defer {
            if let inbound = activeInbound {
                inbound.closeSafely()
                try? FileManager.default.removeItem(at: inbound.tempURL)
            }
        }

        while true {
            // 1. Drain any immediately available incoming frames first so full-duplex servers never stall
            while try transport.hasReadableData(timeoutMs: 0) {
                let shouldBreak = try processOneIncomingFrame(
                    timeout: timeout,
                    activeOutbound: &activeOutbound,
                    activeInbound: &activeInbound,
                    remoteEOBCount: &remoteEOBCount,
                    localEOBSent: localEOBSent,
                    remoteIsBinkp11: remoteIsBinkp11,
                    result: &result
                )
                if shouldBreak { return }
                if remoteEOBCount >= 1 && activeInbound == nil && !localEOBSent {
                    break
                }
            }

            // 2. Start next outbound file if idle
            if activeOutbound == nil && !outboundQueue.isEmpty {
                let nextURL = outboundQueue.removeFirst()
                if let fileData = try? Data(contentsOf: nextURL) {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: nextURL.path)
                    let modDate = (attrs?[.modificationDate] as? Date) ?? Date()
                    let mtime = Int64(modDate.timeIntervalSince1970)
                    let fileInfo = BinkpFileInfo(
                        filename: nextURL.lastPathComponent,
                        size: Int64(fileData.count),
                        timestamp: mtime,
                        offset: 0
                    )
                    activeOutbound = OutboundTransfer(
                        url: nextURL,
                        info: fileInfo,
                        data: fileData,
                        offset: 0,
                        headerSent: false,
                        dataCompleted: false
                    )
                }
            }

            // 3. Send next outbound header or data chunk
            if var out = activeOutbound {
                if !out.headerSent {
                    logger("Binkp: sending \(out.info.filename) (\(out.info.size) bytes)")
                    try transport.writeFrame(.command(.mFile, out.info.formatArgument(includeOffset: true)), timeout: timeout)
                    out.headerSent = true
                    if out.data.isEmpty {
                        out.dataCompleted = true
                    }
                    activeOutbound = out
                    continue
                } else if !out.dataCompleted {
                    let safeOffset = max(0, min(out.offset, out.data.count))
                    if safeOffset >= out.data.count {
                        out.dataCompleted = true
                    } else {
                        let end = min(safeOffset + BinkpClient.sendChunkSize, out.data.count)
                        let chunk = out.data.subdata(in: safeOffset..<end)
                        try transport.writeFrame(.data(chunk), timeout: timeout)
                        result.bytesSent += Int64(chunk.count)
                        out.offset = end
                        if out.offset >= out.data.count {
                            out.dataCompleted = true
                        }
                    }
                    activeOutbound = out
                    continue
                }
            }

            // 4. If no outbound files remain and none pending ack, send M_EOB
            if activeOutbound == nil && outboundQueue.isEmpty && !localEOBSent {
                try transport.writeFrame(.command(.mEob, ""), timeout: timeout)
                localEOBSent = true
                localEOBCount += 1
            }

            // 5. Check Binkp/1.1 termination condition: both sides sent EOB and no active transfers
            if localEOBSent && remoteEOBCount >= 1 && activeOutbound == nil && activeInbound == nil {
                if remoteIsBinkp11 || remoteEOBCount >= 2 {
                    break
                }
                // For Binkp/1.0, send second EOB if needed and finish
                if localEOBCount < 2 {
                    try transport.writeFrame(.command(.mEob, ""), timeout: timeout)
                    localEOBCount += 1
                }
                // Wait briefly for remote's second EOB or socket close
                if (try? transport.hasReadableData(timeoutMs: 1000)) == true {
                    let shouldBreak = try processOneIncomingFrame(
                        timeout: timeout,
                        activeOutbound: &activeOutbound,
                        activeInbound: &activeInbound,
                        remoteEOBCount: &remoteEOBCount,
                        localEOBSent: localEOBSent,
                        remoteIsBinkp11: remoteIsBinkp11,
                        result: &result
                    )
                    if shouldBreak { return }
                } else {
                    break
                }
                if remoteEOBCount >= 2 && activeInbound == nil {
                    break
                }
            }

            // 6. Block waiting for next incoming frame (e.g., M_GOT, M_FILE, data, M_EOB)
            let shouldBreak = try processOneIncomingFrame(
                timeout: timeout,
                activeOutbound: &activeOutbound,
                activeInbound: &activeInbound,
                remoteEOBCount: &remoteEOBCount,
                localEOBSent: localEOBSent,
                remoteIsBinkp11: remoteIsBinkp11,
                result: &result
            )
            if shouldBreak { return }
        }
    }

    private func processOneIncomingFrame(
        timeout: TimeInterval,
        activeOutbound: inout OutboundTransfer?,
        activeInbound: inout InboundTransfer?,
        remoteEOBCount: inout Int,
        localEOBSent: Bool,
        remoteIsBinkp11: Bool,
        result: inout BinkpSessionResult
    ) throws -> Bool {
        let frame: BinkpFrame
        do {
            frame = try transport.readFrame(timeout: timeout)
        } catch BinkpTransportError.connectionClosed {
            // Remote closed cleanly after both EOBs were exchanged
            if localEOBSent && remoteEOBCount >= 1 && activeOutbound == nil && activeInbound == nil {
                return true
            }
            throw BinkpTransportError.connectionClosed
        }

        switch frame {
        case .command(.mFile, let args):
            guard let info = BinkpFileInfo.parse(args) else {
                logger("Binkp: ignoring malformed M_FILE: \(args)")
                return false
            }

            // Clean up any unfinished previous inbound transfer
            if let prev = activeInbound {
                prev.closeSafely()
                try? FileManager.default.removeItem(at: prev.tempURL)
                activeInbound = nil
            }

            // If remote starts at non-zero offset (or -1 probe), request from offset 0
            if let offset = info.offset, offset != 0 {
                let req = BinkpFileInfo(filename: info.filename, size: info.size, timestamp: info.timestamp, offset: 0)
                try transport.writeFrame(.command(.mGet, req.formatArgument(includeOffset: true)), timeout: timeout)
                return false
            }

            logger("Binkp: receiving \(info.filename) (\(info.size) bytes)")

            if info.size == 0 {
                let savedURL = try storage.saveInboundFile(data: Data(), filename: info.filename)
                result.receivedFiles.append(savedURL)
                try transport.writeFrame(.command(.mGot, info.formatArgument(includeOffset: false)), timeout: timeout)
                logger("Binkp: received \(info.filename) (0 bytes)")
                return false
            }

            let tempURL = storage.temporaryInboundURL(for: info.filename)
            guard FileManager.default.createFile(atPath: tempURL.path, contents: nil, attributes: nil),
                  let handle = try? FileHandle(forWritingTo: tempURL) else {
                throw BinkpSessionError.fileIOError("Cannot open temporary file for \(info.filename)")
            }
            activeInbound = InboundTransfer(info: info, tempURL: tempURL, handle: handle)

        case .data(let chunk):
            guard let inbound = activeInbound else {
                logger("Binkp: ignoring unexpected data frame (\(chunk.count) bytes) with no active M_FILE")
                return false
            }
            let remaining = max(Int64(0), inbound.info.size - inbound.bytesWritten)
            let bytesToTake = Int(min(remaining, Int64(chunk.count)))
            if bytesToTake > 0 {
                let toWrite = bytesToTake == chunk.count ? chunk : chunk.prefix(bytesToTake)
                try inbound.write(toWrite)
                inbound.bytesWritten += Int64(toWrite.count)
                result.bytesReceived += Int64(toWrite.count)
            }

            if inbound.bytesWritten >= inbound.info.size {
                inbound.closeSafely()
                activeInbound = nil
                let savedURL = try storage.moveIntoInbound(from: inbound.tempURL, filename: inbound.info.filename)
                result.receivedFiles.append(savedURL)
                try transport.writeFrame(.command(.mGot, inbound.info.formatArgument(includeOffset: false)), timeout: timeout)
                logger("Binkp: received \(inbound.info.filename) (\(inbound.info.size) bytes)")
            }

        case .command(.mGot, let args):
            if let out = activeOutbound {
                let gotInfo = BinkpFileInfo.parse(args)
                if gotInfo == nil || gotInfo?.filename == out.info.filename {
                    storage.removeOutboundFile(at: out.url)
                    result.sentFiles.append(out.info.filename)
                    logger("Binkp: boss confirmed receipt (M_GOT) of \(out.info.filename)")
                    activeOutbound = nil
                }
            }

        case .command(.mSkip, let args):
            if let out = activeOutbound {
                logger("Binkp: boss skipped \(out.info.filename) (\(args)); keeping in outbox")
                activeOutbound = nil
            }

        case .command(.mGet, let args):
            if var out = activeOutbound, let req = BinkpFileInfo.parse(args), req.filename == out.info.filename {
                let newOffset = Int(max(0, min(Int64(out.data.count), req.offset ?? 0)))
                logger("Binkp: boss requested \(out.info.filename) from offset \(newOffset)")
                out.offset = newOffset
                out.dataCompleted = (newOffset >= out.data.count)
                let resumeInfo = BinkpFileInfo(
                    filename: out.info.filename,
                    size: out.info.size,
                    timestamp: out.info.timestamp,
                    offset: Int64(newOffset)
                )
                try transport.writeFrame(.command(.mFile, resumeInfo.formatArgument(includeOffset: true)), timeout: timeout)
                out.headerSent = true
                activeOutbound = out
            }

        case .command(.mEob, _):
            remoteEOBCount += 1

        case .command(.mNul, let info):
            if !info.isEmpty {
                logger("Binkp: remote NUL: \(info)")
            }

        case .command(.mErr, let msg):
            throw BinkpSessionError.remoteError(msg)

        case .command(.mBsy, let msg):
            throw BinkpSessionError.remoteBusy(msg)

        default:
            logger("Binkp: ignoring frame \(frame)")
        }

        return false
    }

    private static func formatBinkpTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }
}
