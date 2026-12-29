//
//  SettingsHelper.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 21/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

public class SettingsHelper {

    public static let MAX_NAME_LENGTH = 36
    public static let MAX_STATION_LENGTH = 64
    public static let MAX_LOCATION_LENGTH = 72
    public static let MAX_ORIGIN_LENGTH = 56
    public static let MAX_TEARLINE_LENGTH = 64
    public static let MAX_PACKET_PASSWORD_LENGTH = 8

    public static let DEFAULT_BINKP_PORT = 24554
    public static let DEFAULT_CONNECTION_TIMEOUT = 30
    public static let DEFAULT_NODELIST_ATTRS = "115200,TCP,BINKP"
    public static let DEFAULT_AUTO_POLL_TIMES_STRING = "08:00, 20:00"
    public static let DEFAULT_AUTO_POLL_TIMES: [ScheduledPollTime] = [
        ScheduledPollTime(hour: 8, minute: 0)!,
        ScheduledPollTime(hour: 20, minute: 0)!
    ]
    public static let DEFAULT_CODEPAGE = "auto"
    public static let DEFAULT_REPLACE_N = "yes"
    public static let DEFAULT_FONT_SIZE = 14
    public static let DEFAULT_APPEARANCE_MODE = "system"
    public static let DEFAULT_MAX_MESSAGES = 300

    public static let SUPPORTED_APPEARANCE_MODES: [(value: String, title: String)] = [
        ("system", "System Default"),
        ("light", "Light"),
        ("dark", "Dark")
    ]

    public static let SUPPORTED_CODEPAGES: [(value: String, title: String)] = [
        ("auto", "Device settings"),
        ("CP437", "CP437 (Western Europe and USA)"),
        ("CP866", "CP866 (Cyrillic)"),
        ("CP850", "CP850 (Multilingual Latin-1)"),
        ("CP1251", "CP1251 (Windows Cyrillic)"),
        ("UTF-8", "UTF-8 (Unicode)")
    ]

    public static let SUPPORTED_FONT_SIZES: [Int] = [8, 10, 12, 14, 16, 18, 20, 24, 26, 30]

    /// Settings validation errors
    public enum SettingsError: Error, Equatable {
        case noSysopName
        case sysopNameTooLong
        case noStationName
        case stationNameTooLong
        case noLocation
        case locationTooLong
        case noSystemAddress
        case badSystemAddress
        case badNodelistAttributes
        case noUplinkFtnAddr
        case badUplinkFtnAddr
        case noUplinkInetAddr
        case badUplinkInetAddr
        case noUplinkInetPort
        case badUplinkInetPort
        case packetPasswordTooLong
        case badConnectionTimeout
        case badAutoPollTimes
        case noAutoPollTimes
        case originTooLong
        case tearlineTooLong
        case badMaxMsgNumber
    }

    /// Keys of settings for accessing user defaults
    public struct Keys {
        static let sysopName = "sysopName"
        static let stationName = "stationName"
        static let location = "location"
        static let ftnAddrs = "ftnAddrs"
        static let ndlAttrs = "nodelistAttrs"
        static let uplinkFtn = "uplinkFtnAddr"
        static let uplinkInet = "uplinkInetAddr"
        static let uplinkPort = "uplinkInetPort"
        static let uplinkPassword = "uplinkPassword"
        static let packetPassword = "packetPassword"
        static let useCramMD5 = "useCramMD5"
        static let autoTossAfterPoll = "autoTossAfterPoll"
        static let connectionTimeout = "connectionTimeout"
        static let autoPollEnabled = "autoPollEnabled"
        static let autoPollTimes = "autoPollTimes"
        static let origin = "origin"
        static let tearline = "tearline"
        static let codepage = "codepage"
        static let replaceRussianN = "replaceN"
        static let newMessageHeader = "newmsghead"
        static let replyHeader = "replymsghead"
        static let signature = "signature"
        static let fontSize = "msgFontSize"
        static let useFixedWidthFont = "useFixedWidthFont"
        static let appearanceMode = "appearanceMode"
        static let maxMsgNumber = "maxMessagesNumber"
    }

    /// Unvalidated editable settings model for binding with UI forms.
    public struct RawSettings {
        var sysopName: String
        var stationName: String
        var location: String
        var ftnAddrs: String
        var nodelistAttributes: String
        var uplinkFtnAddr: String
        var uplinkInetAddr: String
        var uplinkInetPort: String
        var uplinkPassword: String
        var packetPassword: String
        var useCramMD5: Bool
        var autoTossAfterPoll: Bool
        var connectionTimeout: String
        var autoPollEnabled: Bool
        var autoPollTimes: String
        var origin: String
        var tearline: String
        var codepage: String
        var replaceRussianN: Bool
        var newMessageHeader: String
        var replyHeader: String
        var signature: String
        var fontSize: Int
        var useFixedWidthFont: Bool
        var appearanceMode: String
        var maxMsgNumber: String

        public static func defaults() -> RawSettings {
            return RawSettings(
                sysopName: "",
                stationName: "",
                location: "",
                ftnAddrs: "",
                nodelistAttributes: DEFAULT_NODELIST_ATTRS,
                uplinkFtnAddr: "",
                uplinkInetAddr: "",
                uplinkInetPort: String(DEFAULT_BINKP_PORT),
                uplinkPassword: "",
                packetPassword: "",
                useCramMD5: true,
                autoTossAfterPoll: true,
                connectionTimeout: String(DEFAULT_CONNECTION_TIMEOUT),
                autoPollEnabled: false,
                autoPollTimes: DEFAULT_AUTO_POLL_TIMES_STRING,
                origin: "",
                tearline: "",
                codepage: DEFAULT_CODEPAGE,
                replaceRussianN: true,
                newMessageHeader: "",
                replyHeader: "",
                signature: "",
                fontSize: DEFAULT_FONT_SIZE,
                useFixedWidthFont: false,
                appearanceMode: DEFAULT_APPEARANCE_MODE,
                maxMsgNumber: String(DEFAULT_MAX_MESSAGES)
            )
        }
    }

    /// Helper to read a boolean that may have been stored either as Bool (in-app UI)
    /// or as "yes"/"no" String (Settings.bundle PSMultiValueSpecifier).
    private static func readBool(from defaults: UserDefaults, forKey key: String, defaultValue: Bool) -> Bool {
        guard let raw = defaults.object(forKey: key) else {
            return defaultValue
        }
        if let str = raw as? String {
            let lowered = str.trimmingCharacters(in: .whitespaces).lowercased()
            if lowered == "yes" || lowered == "true" || lowered == "1" {
                return true
            }
            if lowered == "no" || lowered == "false" || lowered == "0" {
                return false
            }
            return defaultValue
        }
        if let boolVal = raw as? Bool {
            return boolVal
        }
        if let numVal = raw as? NSNumber {
            return numVal.boolValue
        }
        return defaultValue
    }

    /// Loads raw settings from UserDefaults without throwing validation errors,
    /// allowing the Settings UI to display and edit incomplete configurations.
    public static func loadRawSettings(from defaults: UserDefaults = .standard) -> RawSettings {
        let portStr: String
        if let p = defaults.string(forKey: Keys.uplinkPort), !p.trimmingCharacters(in: .whitespaces).isEmpty {
            portStr = p.trimmingCharacters(in: .whitespaces)
        } else {
            portStr = String(DEFAULT_BINKP_PORT)
        }

        let timeoutStr: String
        if let t = defaults.string(forKey: Keys.connectionTimeout), !t.trimmingCharacters(in: .whitespaces).isEmpty {
            timeoutStr = t.trimmingCharacters(in: .whitespaces)
        } else {
            timeoutStr = String(DEFAULT_CONNECTION_TIMEOUT)
        }

        let fontSizeVal: Int
        if let f = defaults.string(forKey: Keys.fontSize), let parsed = Int(f) {
            fontSizeVal = parsed
        } else {
            fontSizeVal = DEFAULT_FONT_SIZE
        }

        let maxMsgStr: String
        if let m = defaults.string(forKey: Keys.maxMsgNumber), !m.trimmingCharacters(in: .whitespaces).isEmpty {
            maxMsgStr = m.trimmingCharacters(in: .whitespaces)
        } else {
            maxMsgStr = String(DEFAULT_MAX_MESSAGES)
        }

        let ndlStr = defaults.string(forKey: Keys.ndlAttrs) ?? DEFAULT_NODELIST_ATTRS
        let autoPollTimesStr = defaults.string(forKey: Keys.autoPollTimes) ?? DEFAULT_AUTO_POLL_TIMES_STRING

        return RawSettings(
            sysopName: defaults.string(forKey: Keys.sysopName) ?? "",
            stationName: defaults.string(forKey: Keys.stationName) ?? "",
            location: defaults.string(forKey: Keys.location) ?? "",
            ftnAddrs: defaults.string(forKey: Keys.ftnAddrs) ?? "",
            nodelistAttributes: ndlStr,
            uplinkFtnAddr: defaults.string(forKey: Keys.uplinkFtn) ?? "",
            uplinkInetAddr: defaults.string(forKey: Keys.uplinkInet) ?? "",
            uplinkInetPort: portStr,
            uplinkPassword: defaults.string(forKey: Keys.uplinkPassword) ?? "",
            packetPassword: defaults.string(forKey: Keys.packetPassword) ?? "",
            useCramMD5: readBool(from: defaults, forKey: Keys.useCramMD5, defaultValue: true),
            autoTossAfterPoll: readBool(from: defaults, forKey: Keys.autoTossAfterPoll, defaultValue: true),
            connectionTimeout: timeoutStr,
            autoPollEnabled: readBool(from: defaults, forKey: Keys.autoPollEnabled, defaultValue: false),
            autoPollTimes: autoPollTimesStr,
            origin: defaults.string(forKey: Keys.origin) ?? "",
            tearline: defaults.string(forKey: Keys.tearline) ?? "",
            codepage: defaults.string(forKey: Keys.codepage) ?? DEFAULT_CODEPAGE,
            replaceRussianN: readBool(from: defaults, forKey: Keys.replaceRussianN, defaultValue: true),
            newMessageHeader: defaults.string(forKey: Keys.newMessageHeader) ?? "",
            replyHeader: defaults.string(forKey: Keys.replyHeader) ?? "",
            signature: defaults.string(forKey: Keys.signature) ?? "",
            fontSize: fontSizeVal,
            useFixedWidthFont: readBool(from: defaults, forKey: Keys.useFixedWidthFont, defaultValue: false),
            appearanceMode: defaults.string(forKey: Keys.appearanceMode) ?? DEFAULT_APPEARANCE_MODE,
            maxMsgNumber: maxMsgStr
        )
    }

    /// Validates a RawSettings struct and produces an immutable InstanceSettings.
    public static func validate(_ raw: RawSettings) throws -> InstanceSettings {
        let settings = InstanceSettings()

        settings.sysopName = raw.sysopName.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.sysopName.isEmpty {
            throw SettingsError.noSysopName
        }
        if settings.sysopName.utf8.count > MAX_NAME_LENGTH {
            throw SettingsError.sysopNameTooLong
        }

        settings.stationName = raw.stationName.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.stationName.isEmpty {
            throw SettingsError.noStationName
        }
        if settings.stationName.utf8.count > MAX_STATION_LENGTH {
            throw SettingsError.stationNameTooLong
        }

        settings.location = raw.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.location.isEmpty {
            throw SettingsError.noLocation
        }
        if settings.location.utf8.count > MAX_LOCATION_LENGTH {
            throw SettingsError.locationTooLong
        }

        let txtAddresses = raw.ftnAddrs
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
        if txtAddresses.isEmpty {
            throw SettingsError.noSystemAddress
        }
        settings.ftnAddresses.reserveCapacity(txtAddresses.count)
        for txtAddress in txtAddresses {
            do {
                let address = try FTNAddress(address: String(txtAddress))
                settings.ftnAddresses.append(address)
            } catch {
                throw SettingsError.badSystemAddress
            }
        }

        settings.nodelistAttributes = raw.nodelistAttributes.trimmingCharacters(in: .whitespacesAndNewlines)
        for char in settings.nodelistAttributes.utf8 {
            // non-control ASCII excluding dot //
            if char <= 32 || char >= 127 || char == 46 {
                throw SettingsError.badNodelistAttributes
            }
        }

        let txtUplinkFtn = raw.uplinkFtnAddr.trimmingCharacters(in: .whitespacesAndNewlines)
        if txtUplinkFtn.isEmpty {
            throw SettingsError.noUplinkFtnAddr
        }
        do {
            settings.uplinkFtnAddress = try FTNAddress(address: txtUplinkFtn)
        } catch {
            throw SettingsError.badUplinkFtnAddr
        }

        settings.uplinkInetAddress = raw.uplinkInetAddr.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.uplinkInetAddress.isEmpty {
            throw SettingsError.noUplinkInetAddr
        }
        for char in settings.uplinkInetAddress.utf8 {
            if char <= 32 || char >= 127 {
                throw SettingsError.badUplinkInetAddr
            }
        }

        let txtPort = raw.uplinkInetPort.trimmingCharacters(in: .whitespacesAndNewlines)
        if txtPort.isEmpty {
            settings.uplinkInetPort = DEFAULT_BINKP_PORT
        } else if let port = Int(txtPort), port >= 1 && port <= 65535 {
            settings.uplinkInetPort = port
        } else {
            throw SettingsError.badUplinkInetPort
        }

        settings.uplinkPassword = raw.uplinkPassword.trimmingCharacters(in: .whitespacesAndNewlines)

        settings.packetPassword = raw.packetPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.packetPassword.utf8.count > MAX_PACKET_PASSWORD_LENGTH {
            throw SettingsError.packetPasswordTooLong
        }

        settings.useCramMD5 = raw.useCramMD5
        settings.autoTossAfterPoll = raw.autoTossAfterPoll

        let txtTimeout = raw.connectionTimeout.trimmingCharacters(in: .whitespacesAndNewlines)
        if txtTimeout.isEmpty {
            settings.connectionTimeout = DEFAULT_CONNECTION_TIMEOUT
        } else if let timeout = Int(txtTimeout), timeout >= 5 && timeout <= 300 {
            settings.connectionTimeout = timeout
        } else {
            throw SettingsError.badConnectionTimeout
        }

        settings.autoPollEnabled = raw.autoPollEnabled
        let parsedPollTimes = try ScheduledPollTime.parseList(raw.autoPollTimes)
        if settings.autoPollEnabled && parsedPollTimes.isEmpty {
            throw SettingsError.noAutoPollTimes
        }
        settings.autoPollTimes = parsedPollTimes

        settings.origin = raw.origin
        if settings.origin.count > MAX_ORIGIN_LENGTH {
            throw SettingsError.originTooLong
        }

        settings.tearline = raw.tearline
        if settings.tearline.count > MAX_TEARLINE_LENGTH {
            throw SettingsError.tearlineTooLong
        }

        settings.codepage = raw.codepage.isEmpty ? DEFAULT_CODEPAGE : raw.codepage
        settings.replaceRussianN = raw.replaceRussianN
        settings.newMessageHeader = raw.newMessageHeader
        settings.replyHeader = raw.replyHeader
        settings.signature = raw.signature
        settings.fontSize = raw.fontSize > 0 ? raw.fontSize : DEFAULT_FONT_SIZE
        settings.useFixedWidthFont = raw.useFixedWidthFont
        let normalizedAppearance = raw.appearanceMode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalizedAppearance == "light" || normalizedAppearance == "dark" || normalizedAppearance == "system" {
            settings.appearanceMode = normalizedAppearance
        } else {
            settings.appearanceMode = DEFAULT_APPEARANCE_MODE
        }

        let txtMaxMsg = raw.maxMsgNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        if txtMaxMsg.isEmpty {
            settings.maxMsgNumber = DEFAULT_MAX_MESSAGES
        } else if let maxMsg = Int(txtMaxMsg), maxMsg >= 0 {
            settings.maxMsgNumber = maxMsg
        } else {
            throw SettingsError.badMaxMsgNumber
        }

        return settings
    }

    /// Validates, persists to UserDefaults, and refreshes GlobalSettings (when saving to .standard).
    @discardableResult
    public static func saveSettings(_ raw: RawSettings, to defaults: UserDefaults = .standard) throws -> InstanceSettings {
        let validated = try validate(raw)
        persistRaw(raw, to: defaults)
        if defaults === UserDefaults.standard {
            GlobalSettings.instance.settings = validated
        }
        return validated
    }

    /// Persists appearance preferences immediately so Dark Mode and font size changes take effect right away,
    /// even if FidoNet node settings are not yet completely configured.
    public static func persistAppearancePreferences(
        fontSize: Int,
        useFixedWidthFont: Bool,
        appearanceMode: String,
        to defaults: UserDefaults = .standard
    ) {
        let validSize = fontSize > 0 ? fontSize : DEFAULT_FONT_SIZE
        let normalizedAppearance = appearanceMode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let finalAppearance = (normalizedAppearance == "light" || normalizedAppearance == "dark" || normalizedAppearance == "system")
            ? normalizedAppearance
            : DEFAULT_APPEARANCE_MODE

        defaults.set(String(validSize), forKey: Keys.fontSize)
        defaults.set(useFixedWidthFont, forKey: Keys.useFixedWidthFont)
        defaults.set(finalAppearance, forKey: Keys.appearanceMode)
        defaults.synchronize()

        if defaults === UserDefaults.standard {
            if let current = GlobalSettings.instance.settings {
                current.fontSize = validSize
                current.useFixedWidthFont = useFixedWidthFont
                current.appearanceMode = finalAppearance
                GlobalSettings.instance.settings = current
            } else {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: GlobalSettings.settingsChangedNotification, object: nil)
                }
            }
        }
    }

    /// Persists raw values directly to UserDefaults (compatible with Settings.bundle keys).
    public static func persistRaw(_ raw: RawSettings, to defaults: UserDefaults = .standard) {
        defaults.set(raw.sysopName.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.sysopName)
        defaults.set(raw.stationName.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.stationName)
        defaults.set(raw.location.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.location)
        defaults.set(raw.ftnAddrs.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.ftnAddrs)
        defaults.set(raw.nodelistAttributes.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.ndlAttrs)
        defaults.set(raw.uplinkFtnAddr.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.uplinkFtn)
        defaults.set(raw.uplinkInetAddr.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.uplinkInet)
        let port = raw.uplinkInetPort.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(port.isEmpty ? String(DEFAULT_BINKP_PORT) : port, forKey: Keys.uplinkPort)
        defaults.set(raw.uplinkPassword.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.uplinkPassword)
        defaults.set(raw.packetPassword.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.packetPassword)
        defaults.set(raw.useCramMD5, forKey: Keys.useCramMD5)
        defaults.set(raw.autoTossAfterPoll, forKey: Keys.autoTossAfterPoll)
        let timeout = raw.connectionTimeout.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(timeout.isEmpty ? String(DEFAULT_CONNECTION_TIMEOUT) : timeout, forKey: Keys.connectionTimeout)
        defaults.set(raw.autoPollEnabled, forKey: Keys.autoPollEnabled)
        if let normalizedTimes = try? ScheduledPollTime.parseList(raw.autoPollTimes) {
            defaults.set(ScheduledPollTime.formatList(normalizedTimes), forKey: Keys.autoPollTimes)
        } else {
            defaults.set(raw.autoPollTimes.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.autoPollTimes)
        }
        defaults.set(raw.origin, forKey: Keys.origin)
        defaults.set(raw.tearline, forKey: Keys.tearline)
        defaults.set(raw.codepage.isEmpty ? DEFAULT_CODEPAGE : raw.codepage, forKey: Keys.codepage)
        // Store "yes"/"no" to remain compatible with Settings.bundle PSMultiValueSpecifier
        defaults.set(raw.replaceRussianN ? "yes" : "no", forKey: Keys.replaceRussianN)
        defaults.set(raw.newMessageHeader, forKey: Keys.newMessageHeader)
        defaults.set(raw.replyHeader, forKey: Keys.replyHeader)
        defaults.set(raw.signature, forKey: Keys.signature)
        defaults.set(String(raw.fontSize), forKey: Keys.fontSize)
        defaults.set(raw.useFixedWidthFont, forKey: Keys.useFixedWidthFont)
        let normalizedAppearance = raw.appearanceMode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        defaults.set(
            (normalizedAppearance == "light" || normalizedAppearance == "dark" || normalizedAppearance == "system")
                ? normalizedAppearance
                : DEFAULT_APPEARANCE_MODE,
            forKey: Keys.appearanceMode
        )
        let maxMsg = raw.maxMsgNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(maxMsg.isEmpty ? String(DEFAULT_MAX_MESSAGES) : maxMsg, forKey: Keys.maxMsgNumber)
        defaults.synchronize()
    }

    public static func retrieveSettings() throws {
        let settings = try retrieveSettings(from: .standard)
        GlobalSettings.instance.settings = settings
    }

    public static func retrieveSettings(from defaults: UserDefaults) throws -> InstanceSettings {
        let raw = loadRawSettings(from: defaults)
        return try validate(raw)
    }

    public static func getErrorMessage(error: SettingsError) -> String {
        switch error {
        case .noSysopName:
            return NSLocalizedString("User name is not specified", comment: "")
        case .sysopNameTooLong:
            return NSLocalizedString("User name must be no longer than 36 symbols", comment: "")
        case .noStationName:
            return NSLocalizedString("Station name is not specified", comment: "")
        case .stationNameTooLong:
            return NSLocalizedString("Station name is longer than 64 symbols", comment: "")
        case .noLocation:
            return NSLocalizedString("Primary location of the station if not specified", comment: "")
        case .locationTooLong:
            return NSLocalizedString("Primary station location is longer than 72 symbols", comment: "")
        case .noSystemAddress:
            return NSLocalizedString("FTN-addresses of the station are not specified", comment: "")
        case .badSystemAddress:
            return NSLocalizedString("Malformed FTN-addresses of the station", comment: "")
        case .badNodelistAttributes:
            return NSLocalizedString("Nodelist attributes contain disallowed characters", comment: "")
        case .noUplinkFtnAddr:
            return NSLocalizedString("FTN-addresses of uplink node is not specified", comment: "")
        case .badUplinkFtnAddr:
            return NSLocalizedString("Malformed FTN-addresses of uplink node", comment: "")
        case .noUplinkInetAddr:
            return NSLocalizedString("Uplink Inet address not set", comment: "")
        case .badUplinkInetAddr:
            return NSLocalizedString("Uplink inet address is incorrect", comment: "")
        case .noUplinkInetPort:
            return NSLocalizedString("Uplink TCP port is not set", comment: "")
        case .badUplinkInetPort:
            return NSLocalizedString("Incorrect uplink TCP port is specified", comment: "")
        case .packetPasswordTooLong:
            return NSLocalizedString("Packet password must be no longer than 8 characters", comment: "")
        case .badConnectionTimeout:
            return NSLocalizedString("Connection timeout must be between 5 and 300 seconds", comment: "")
        case .badAutoPollTimes:
            return NSLocalizedString("Invalid scheduled poll time format (use HH:mm, e.g. 08:00, 20:00)", comment: "")
        case .noAutoPollTimes:
            return NSLocalizedString("Add at least one scheduled poll time when automatic polling is enabled", comment: "")
        case .originTooLong:
            return NSLocalizedString("Origin text must be not longer than 56 symbols", comment: "")
        case .tearlineTooLong:
            return NSLocalizedString("Tearline must be not longer than 64 symbols", comment: "")
        case .badMaxMsgNumber:
            return NSLocalizedString("Incorrect value of default maximum messages number", comment: "")
        }
    }
}
