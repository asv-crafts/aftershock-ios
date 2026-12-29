//
//  AoplicationSettings.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 29/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

/// A holder of settings for tasks instances.
/// It allows any task to have immutable set of settings
/// for its lifetime. This prevents from changing settings
/// while some task is active which in turn may cause
/// undefined task behaviour.
public class InstanceSettings {
    public var sysopName = ""
    public var stationName = ""
    public var location = ""
    public var ftnAddresses: [FTNAddress] = []
    public var nodelistAttributes = ""
    public var uplinkFtnAddress: FTNAddress = FTNAddress()
    public var uplinkInetAddress = ""
    public var uplinkInetPort = SettingsHelper.DEFAULT_BINKP_PORT
    public var uplinkPassword = ""
    public var packetPassword = ""
    public var useCramMD5 = true
    public var autoTossAfterPoll = true
    public var connectionTimeout = SettingsHelper.DEFAULT_CONNECTION_TIMEOUT
    public var autoPollEnabled = false
    public var autoPollTimes: [ScheduledPollTime] = SettingsHelper.DEFAULT_AUTO_POLL_TIMES
    public var origin = ""
    public var tearline = ""
    public var codepage = SettingsHelper.DEFAULT_CODEPAGE
    public var replaceRussianN = true
    public var newMessageHeader = ""
    public var replyHeader = ""
    public var signature = ""
    public var fontSize = SettingsHelper.DEFAULT_FONT_SIZE
    public var useFixedWidthFont = false
    public var appearanceMode = SettingsHelper.DEFAULT_APPEARANCE_MODE
    public var maxMsgNumber = SettingsHelper.DEFAULT_MAX_MESSAGES

    public init() {
    }

    public init(_ otherSettings: InstanceSettings) {
        sysopName = otherSettings.sysopName
        stationName = otherSettings.stationName
        location = otherSettings.location
        // "manual" deep copy of addresses array //
        ftnAddresses.removeAll()
        ftnAddresses.reserveCapacity(otherSettings.ftnAddresses.count)
        for address in otherSettings.ftnAddresses {
            ftnAddresses.append(FTNAddress(address))
        }
        nodelistAttributes = otherSettings.nodelistAttributes
        uplinkFtnAddress = FTNAddress(otherSettings.uplinkFtnAddress)
        uplinkInetAddress = otherSettings.uplinkInetAddress
        uplinkInetPort = otherSettings.uplinkInetPort
        uplinkPassword = otherSettings.uplinkPassword
        packetPassword = otherSettings.packetPassword
        useCramMD5 = otherSettings.useCramMD5
        autoTossAfterPoll = otherSettings.autoTossAfterPoll
        connectionTimeout = otherSettings.connectionTimeout
        autoPollEnabled = otherSettings.autoPollEnabled
        autoPollTimes = otherSettings.autoPollTimes
        origin = otherSettings.origin
        tearline = otherSettings.tearline
        codepage = otherSettings.codepage
        replaceRussianN = otherSettings.replaceRussianN
        newMessageHeader = otherSettings.newMessageHeader
        replyHeader = otherSettings.replyHeader
        signature = otherSettings.signature
        fontSize = otherSettings.fontSize
        useFixedWidthFont = otherSettings.useFixedWidthFont
        appearanceMode = otherSettings.appearanceMode
        maxMsgNumber = otherSettings.maxMsgNumber
    }

    public var primaryAddress: FTNAddress? {
        return ftnAddresses.first
    }

    public var ftnAddressesString: String {
        return ftnAddresses.map { $0.string4D }.joined(separator: " ")
    }

    /// Packet password used in Type 2+ .PKT headers (max 8 bytes).
    /// Falls back to uplink session password (truncated to 8 bytes) if not explicitly set.
    public var effectivePacketPassword: String {
        let pwd = packetPassword.isEmpty ? uplinkPassword : packetPassword
        return String(pwd.prefix(SettingsHelper.MAX_PACKET_PASSWORD_LENGTH))
    }

    /// Effective nodelist attributes sent in Binkp M_NUL NDL frame.
    public var effectiveNodelistAttributes: String {
        return nodelistAttributes.isEmpty ? SettingsHelper.DEFAULT_NODELIST_ATTRS : nodelistAttributes
    }
}
