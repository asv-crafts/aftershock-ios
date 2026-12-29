//
//  GlobalSettings.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 30/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

/// A holder of application settings. This class may contain
/// only validated set of settings.
public class GlobalSettings {

    public static let instance = GlobalSettings()
    public static let settingsChangedNotification = Notification.Name("AftershockSettingsDidChange")

    private let accessQueue = DispatchQueue(label: "SynchronizedGlobalSettingsAccess")

    /// timestamp of settings in user defaults
    public var defaultsSettingTimestamp = 0

    /// timestamp of settings loaded from user defaults
    public var loadedSettigsTimeStamp = 0

    private var loadedSettings: InstanceSettings?

    public var settings: InstanceSettings? {
        set(newSettings) {
            accessQueue.sync {
                loadedSettings = newSettings
                loadedSettigsTimeStamp = defaultsSettingTimestamp
            }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: GlobalSettings.settingsChangedNotification, object: nil)
            }
        }
        get {
            return accessQueue.sync {
                if defaultsSettingTimestamp > loadedSettigsTimeStamp {
                    return nil
                }
                guard let current = loadedSettings else { return nil }
                return InstanceSettings(current)
            }
        }
    }

    public func invalidate() {
        accessQueue.sync {
            defaultsSettingTimestamp += 1
            loadedSettings = nil
        }
    }
}
