//
//  LogMessage.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 20/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

public class LogMessage {

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    public let timestamp: TimeInterval
    public let text: String

    public var formattedLine: String {
        let timeStr = LogMessage.timeFormatter.string(from: Date(timeIntervalSince1970: timestamp))
        return "[\(timeStr)] \(text)"
    }

    init(timestamp: TimeInterval, message: String) {
        self.timestamp = timestamp
        self.text = message
    }
}
