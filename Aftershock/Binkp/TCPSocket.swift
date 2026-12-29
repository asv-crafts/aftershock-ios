//
//  TCPSocket.swift
//  Aftershock
//
//  POSIX BSD TCP socket transport for Binkp (supports IPv4 & IPv6, timeouts, and cancellation).
//

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum BinkpTransportError: Error, LocalizedError {
    case dnsResolutionFailed(host: String, details: String)
    case connectionFailed(host: String, port: Int, details: String)
    case timeout
    case connectionClosed
    case cancelled
    case protocolError(String)
    case ioError(String)

    public var errorDescription: String? {
        switch self {
        case .dnsResolutionFailed(let host, let details):
            return "Cannot resolve host '\(host)': \(details)"
        case .connectionFailed(let host, let port, let details):
            return "Failed to connect to \(host):\(port) — \(details)"
        case .timeout:
            return "Connection timed out"
        case .connectionClosed:
            return "Remote host closed the connection"
        case .cancelled:
            return "Poll cancelled by user"
        case .protocolError(let msg):
            return "Binkp protocol error: \(msg)"
        case .ioError(let msg):
            return "Socket I/O error: \(msg)"
        }
    }
}

/// Abstract transport interface used by `BinkpClient` (enables unit testing with mock servers).
public protocol BinkpTransport: AnyObject {
    func connect(host: String, port: Int, timeout: TimeInterval) throws
    func writeFrame(_ frame: BinkpFrame, timeout: TimeInterval) throws
    func readFrame(timeout: TimeInterval) throws -> BinkpFrame
    func hasReadableData(timeoutMs: Int32) throws -> Bool
    func close()
    func cancel()
}

/// POSIX TCP socket implementation of `BinkpTransport`.
public final class BinkpTCPSocket: BinkpTransport {

    private static let ignoreSigPipeOnce: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private var fd: Int32 = -1
    private let lock = NSLock()
    private var cancelledFlag = false

    public init() {
        _ = BinkpTCPSocket.ignoreSigPipeOnce
    }

    deinit {
        close()
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledFlag
    }

    public func cancel() {
        lock.lock()
        cancelledFlag = true
        let currentFd = fd
        lock.unlock()
        // Wake up any blocked poll/recv/send cleanly without closing the fd out from under active I/O.
        if currentFd >= 0 {
            _ = shutdown(currentFd, SHUT_RDWR)
        }
    }

    public func close() {
        lock.lock()
        let currentFd = fd
        fd = -1
        lock.unlock()
        if currentFd >= 0 {
            _ = DarwinClose(currentFd)
        }
    }

    private func errnoString(_ code: Int32) -> String {
        if let ptr = strerror(code) {
            return String(cString: ptr)
        }
        return "errno \(code)"
    }

    private func remainingMilliseconds(until deadline: Date) -> Int32 {
        let remainingSec = deadline.timeIntervalSinceNow
        if !remainingSec.isFinite || remainingSec <= 0 {
            return 0
        }
        let ms = remainingSec * 1000.0
        if ms >= Double(Int32.max) {
            return Int32.max
        }
        return Int32(ms)
    }

    public func connect(host: String, port: Int, timeout: TimeInterval) throws {
        lock.lock()
        cancelledFlag = false
        lock.unlock()

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        hints.ai_socktype = SOCK_STREAM
        #else
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        hints.ai_protocol = Int32(IPPROTO_TCP)

        var res: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, String(port), &hints, &res)
        guard status == 0, let addrList = res else {
            let errText: String
            if let gaiPtr = gai_strerror(status) {
                errText = String(cString: gaiPtr)
            } else {
                errText = "status \(status)"
            }
            throw BinkpTransportError.dnsResolutionFailed(host: host, details: errText)
        }
        defer { freeaddrinfo(addrList) }

        var lastErr = "unable to establish TCP connection"
        var ptr: UnsafeMutablePointer<addrinfo>? = addrList

        while let current = ptr {
            if isCancelled {
                throw BinkpTransportError.cancelled
            }

            let sock = socket(current.pointee.ai_family, current.pointee.ai_socktype, current.pointee.ai_protocol)
            if sock < 0 {
                lastErr = errnoString(errno)
                ptr = current.pointee.ai_next
                continue
            }

            // Prevent SIGPIPE on iOS/macOS when remote resets connection
            #if canImport(Darwin)
            var noSigPipe: Int32 = 1
            _ = setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            #endif

            // Non-blocking connect with poll() timeout
            let origFlags = fcntl(sock, F_GETFL, 0)
            if origFlags >= 0 {
                _ = fcntl(sock, F_SETFL, origFlags | O_NONBLOCK)
            }

            let connectRes = DarwinConnect(sock, current.pointee.ai_addr, current.pointee.ai_addrlen)
            var connected = false

            if connectRes == 0 {
                connected = true
            } else if errno == EINPROGRESS {
                let deadline = Date().addingTimeInterval(max(1.0, timeout))
                while true {
                    if isCancelled {
                        _ = DarwinClose(sock)
                        throw BinkpTransportError.cancelled
                    }
                    let remainingMs = remainingMilliseconds(until: deadline)
                    if remainingMs == 0 {
                        lastErr = "timed out"
                        break
                    }
                    var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
                    let pollRes = DarwinPoll(&pfd, 1, min(remainingMs, 250))
                    if pollRes > 0 {
                        var soError: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        if getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 && soError == 0 {
                            connected = true
                        } else {
                            lastErr = errnoString(soError)
                        }
                        break
                    } else if pollRes < 0 && errno != EINTR {
                        lastErr = errnoString(errno)
                        break
                    }
                }
            } else {
                lastErr = errnoString(errno)
            }

            if connected {
                // Restore blocking mode (we still poll before every read/write for clean timeouts)
                if origFlags >= 0 {
                    _ = fcntl(sock, F_SETFL, origFlags)
                }
                lock.lock()
                if cancelledFlag {
                    lock.unlock()
                    _ = DarwinClose(sock)
                    throw BinkpTransportError.cancelled
                }
                self.fd = sock
                lock.unlock()
                return
            }

            _ = DarwinClose(sock)
            ptr = current.pointee.ai_next
        }

        throw BinkpTransportError.connectionFailed(host: host, port: port, details: lastErr)
    }

    public func hasReadableData(timeoutMs: Int32) throws -> Bool {
        if isCancelled { throw BinkpTransportError.cancelled }
        let sock = currentSocket()
        guard sock >= 0 else { throw BinkpTransportError.connectionClosed }

        var pfd = pollfd(fd: sock, events: Int16(POLLIN), revents: 0)
        let res = DarwinPoll(&pfd, 1, timeoutMs)
        if res < 0 {
            if errno == EINTR { return false }
            if isCancelled { throw BinkpTransportError.cancelled }
            throw BinkpTransportError.ioError(errnoString(errno))
        }
        if (pfd.revents & Int16(POLLNVAL)) != 0 {
            throw BinkpTransportError.connectionClosed
        }
        return res > 0 && ((pfd.revents & Int16(POLLIN | POLLHUP | POLLERR)) != 0)
    }

    public func writeFrame(_ frame: BinkpFrame, timeout: TimeInterval) throws {
        let encoded = frame.encode()
        try writeAll(encoded, timeout: timeout)
    }

    public func readFrame(timeout: TimeInterval) throws -> BinkpFrame {
        let headerBytes = try readExact(count: 2, timeout: timeout)
        guard let header = BinkpFrame.decodeHeader(headerBytes) else {
            throw BinkpTransportError.protocolError("Invalid frame header")
        }
        let payload = header.length > 0 ? try readExact(count: header.length, timeout: timeout) : Data()
        guard let frame = BinkpFrame.decode(isCommand: header.isCommand, payload: payload) else {
            throw BinkpTransportError.protocolError("Unknown or empty Binkp command frame")
        }
        return frame
    }

    // MARK: - Low-Level I/O

    private func currentSocket() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        return fd
    }

    private func writeAll(_ data: Data, timeout: TimeInterval) throws {
        let deadline = Date().addingTimeInterval(max(1.0, timeout))
        var totalSent = 0

        try data.withUnsafeBytes { rawPtr in
            guard let base = rawPtr.baseAddress else { return }

            while totalSent < data.count {
                if isCancelled { throw BinkpTransportError.cancelled }
                let sock = currentSocket()
                guard sock >= 0 else { throw BinkpTransportError.connectionClosed }

                let remainingMs = remainingMilliseconds(until: deadline)
                if remainingMs == 0 {
                    throw BinkpTransportError.timeout
                }

                var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
                let pollRes = DarwinPoll(&pfd, 1, min(remainingMs, 250))
                if pollRes == 0 {
                    continue
                } else if pollRes < 0 {
                    if errno == EINTR { continue }
                    if isCancelled { throw BinkpTransportError.cancelled }
                    throw BinkpTransportError.ioError(errnoString(errno))
                }
                if (pfd.revents & Int16(POLLNVAL)) != 0 {
                    throw BinkpTransportError.connectionClosed
                }

                #if canImport(Darwin)
                let flags: Int32 = 0
                #else
                let flags: Int32 = Int32(MSG_NOSIGNAL)
                #endif

                let sent = DarwinSend(sock, base.advanced(by: totalSent), data.count - totalSent, flags)
                if sent > 0 {
                    totalSent += sent
                } else if sent == 0 {
                    throw BinkpTransportError.connectionClosed
                } else {
                    if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK { continue }
                    if isCancelled { throw BinkpTransportError.cancelled }
                    throw BinkpTransportError.ioError(errnoString(errno))
                }
            }
        }
    }

    private func readExact(count: Int, timeout: TimeInterval) throws -> Data {
        if count == 0 { return Data() }
        let deadline = Date().addingTimeInterval(max(1.0, timeout))
        var buffer = [UInt8](repeating: 0, count: count)
        var totalRead = 0

        while totalRead < count {
            if isCancelled { throw BinkpTransportError.cancelled }
            let sock = currentSocket()
            guard sock >= 0 else { throw BinkpTransportError.connectionClosed }

            let remainingMs = remainingMilliseconds(until: deadline)
            if remainingMs == 0 {
                throw BinkpTransportError.timeout
            }

            var pfd = pollfd(fd: sock, events: Int16(POLLIN), revents: 0)
            let pollRes = DarwinPoll(&pfd, 1, min(remainingMs, 250))
            if pollRes == 0 {
                continue
            } else if pollRes < 0 {
                if errno == EINTR { continue }
                if isCancelled { throw BinkpTransportError.cancelled }
                throw BinkpTransportError.ioError(errnoString(errno))
            }
            if (pfd.revents & Int16(POLLNVAL)) != 0 {
                throw BinkpTransportError.connectionClosed
            }

            let received: Int = buffer.withUnsafeMutableBytes { rawPtr in
                guard let base = rawPtr.baseAddress else { return -1 }
                return DarwinRecv(sock, base.advanced(by: totalRead), count - totalRead, 0)
            }

            if received > 0 {
                totalRead += received
            } else if received == 0 {
                throw BinkpTransportError.connectionClosed
            } else {
                if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK { continue }
                if isCancelled { throw BinkpTransportError.cancelled }
                throw BinkpTransportError.ioError(errnoString(errno))
            }
        }

        return Data(buffer)
    }

    // Thin wrappers to avoid shadowing Foundation symbols
    private func DarwinConnect(_ fd: Int32, _ addr: UnsafePointer<sockaddr>, _ len: socklen_t) -> Int32 {
        #if canImport(Darwin)
        return Darwin.connect(fd, addr, len)
        #else
        return Glibc.connect(fd, addr, len)
        #endif
    }

    private func DarwinClose(_ fd: Int32) -> Int32 {
        #if canImport(Darwin)
        return Darwin.close(fd)
        #else
        return Glibc.close(fd)
        #endif
    }

    private func DarwinPoll(_ fds: UnsafeMutablePointer<pollfd>, _ nfds: nfds_t, _ timeout: Int32) -> Int32 {
        #if canImport(Darwin)
        return Darwin.poll(fds, nfds, timeout)
        #else
        return Glibc.poll(fds, nfds, timeout)
        #endif
    }

    private func DarwinSend(_ fd: Int32, _ buf: UnsafeRawPointer, _ len: Int, _ flags: Int32) -> Int {
        #if canImport(Darwin)
        return Darwin.send(fd, buf, len, flags)
        #else
        return Glibc.send(fd, buf, len, flags)
        #endif
    }

    private func DarwinRecv(_ fd: Int32, _ buf: UnsafeMutableRawPointer, _ len: Int, _ flags: Int32) -> Int {
        #if canImport(Darwin)
        return Darwin.recv(fd, buf, len, flags)
        #else
        return Glibc.recv(fd, buf, len, flags)
        #endif
    }
}
