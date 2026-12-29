//
//  PollManager.swift
//  Aftershock
//
//  Coordinates background Binkp polling and inbound FidoNet packet tossing.
//

import Foundation

public enum PollState: Equatable {
    case idle
    case polling
    case tossing
}

public final class PollManager {

    public static let shared = PollManager()
    public static let stateChangedNotification = Notification.Name("AftershockPollStateDidChange")

    private let workQueue = DispatchQueue(label: "com.asvcorp.Aftershock.PollManager")
    private let stateLock = NSLock()
    private var _state: PollState = .idle
    private var activeClient: BinkpClient?

    public var state: PollState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _state
    }

    public var isBusy: Bool {
        return state != .idle
    }

    private init() {}

    /// Starts a Binkp poll to the configured boss node, optionally followed by packet tossing.
    public func startPoll(completion: ((Result<BinkpSessionResult, Error>) -> Void)? = nil) {
        stateLock.lock()
        if _state != .idle {
            stateLock.unlock()
            Logger.instance.log(message: "Poll/toss already in progress")
            return
        }
        _state = .polling
        stateLock.unlock()
        notifyStateChanged()

        workQueue.async { [weak self] in
            guard let self = self else { return }

            do {
                let settings: InstanceSettings
                if let cached = GlobalSettings.instance.settings {
                    settings = cached
                } else {
                    try SettingsHelper.retrieveSettings()
                    guard let loaded = GlobalSettings.instance.settings else {
                        throw SettingsHelper.SettingsError.noSystemAddress
                    }
                    settings = loaded
                }

                let client = BinkpClient(settings: settings, storage: .shared)
                self.stateLock.lock()
                self.activeClient = client
                self.stateLock.unlock()

                let result = try client.poll()

                self.stateLock.lock()
                self.activeClient = nil
                self.stateLock.unlock()

                if !result.sentFiles.isEmpty {
                    MailStorage.shared.markOutboundMessagesSent()
                }

                if settings.autoTossAfterPoll && (MailStorage.shared.inboundCount() > 0 || !result.receivedFiles.isEmpty) {
                    self.setState(.tossing)
                    let processor = PacketProcessor(storage: .shared)
                    _ = processor.processInboundDirectory(settings: settings)
                }

                self.setState(.idle)
                DispatchQueue.main.async {
                    completion?(.success(result))
                }
            } catch {
                self.stateLock.lock()
                self.activeClient = nil
                self.stateLock.unlock()

                let message: String
                if let settingsError = error as? SettingsHelper.SettingsError {
                    message = "Settings error: \(SettingsHelper.getErrorMessage(error: settingsError))"
                } else {
                    message = "Poll failed: \(error.localizedDescription)"
                }
                Logger.instance.log(message: message)
                self.setState(.idle)
                DispatchQueue.main.async {
                    completion?(.failure(error))
                }
            }
        }
    }

    /// Cancels an active Binkp poll if one is running.
    public func cancelPoll() {
        stateLock.lock()
        let client = activeClient
        stateLock.unlock()
        if let client = client {
            Logger.instance.log(message: "Cancelling Binkp session...")
            client.cancel()
        }
    }

    /// Tosses all pending packets/bundles in the inbound directory on the background queue.
    public func tossInboundNow(completion: ((PacketProcessingSummary) -> Void)? = nil) {
        stateLock.lock()
        if _state != .idle {
            stateLock.unlock()
            Logger.instance.log(message: "Poll/toss already in progress")
            return
        }
        _state = .tossing
        stateLock.unlock()
        notifyStateChanged()

        workQueue.async { [weak self] in
            guard let self = self else { return }
            let processor = PacketProcessor(storage: .shared)
            let summary = processor.processInboundDirectory(settings: GlobalSettings.instance.settings)
            self.setState(.idle)
            DispatchQueue.main.async {
                completion?(summary)
            }
        }
    }

    private func setState(_ newState: PollState) {
        stateLock.lock()
        _state = newState
        stateLock.unlock()
        notifyStateChanged()
    }

    private func notifyStateChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: PollManager.stateChangedNotification, object: nil)
        }
    }
}
