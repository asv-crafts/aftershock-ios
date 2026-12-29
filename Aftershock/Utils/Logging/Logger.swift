//
//  Logger.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 20/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

/// A singleton class for logging purposes
public class Logger {

    public static let NOTIFICATION_KEY = "log"
    private static let CAPACITY = 500

    /// Log data storage
    private var data: Queue<LogMessage>

    /// Queue for making Logger thread-safe
    private let accessQueue = DispatchQueue(label: "SynchronizedLoggerAccess")

    /// Instance of the Logger
    public static let instance = Logger()

    private init() {
        data = Queue()
    }

    /// Count of messages in the log
    public var count: Int {
        var result = 0
        accessQueue.sync {
            result = data.count
        }
        return result
    }

    /// Returns a thread-safe snapshot of all messages currently in the log.
    public func snapshot() -> [LogMessage] {
        return accessQueue.sync {
            var items = [LogMessage]()
            let total = data.count
            items.reserveCapacity(total)
            for idx in 0..<total {
                if let msg = data[idx] {
                    items.append(msg)
                }
            }
            return items
        }
    }

    /// Put a message to the log
    public func log(message: String) {
        accessQueue.async {
            // put message to storage //
            self.data.enqueue(LogMessage(timestamp: Date().timeIntervalSince1970,
                                         message: message))

            // drop old messages keeping amount of data within defined capacity
            while self.data.count > Logger.CAPACITY {
                _ = self.data.dequeue()
            }

            // Always post UI log updates on the main queue
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: Notification.Name(Logger.NOTIFICATION_KEY),
                    object: nil
                )
            }
        }
    }

    /// Clear all messages from the log
    public func clear() {
        accessQueue.async {
            self.data.removeAll()
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: Notification.Name(Logger.NOTIFICATION_KEY),
                    object: nil
                )
            }
        }
    }

    /// Get a message from the log using message index
    public func getMessage(index: Int) -> LogMessage? {
        var result: LogMessage?
        accessQueue.sync {
            result = data[index]
        }
        return result
    }
}
