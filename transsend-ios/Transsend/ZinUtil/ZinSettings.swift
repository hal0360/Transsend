//
//  ZinSettings.swift
//  Transsend iOS
//
//  The settings as the app acts on them.
//

import Foundation

/// Each setting as the app acts on it: the managed app configuration's value
/// where the device's MDM supplies one, else the user's preference, else its
/// default (`SystemEnums.Settings`). Android's AMSLibController getters read
/// the RestrictionsManager bundle before SharedPreferences the same way
/// (AMSLibController.java:90-124, 173-424, 694-744).
///
/// Read at the moment of use rather than cached, so a configuration the MDM
/// pushes while the app runs applies at once, as Android's restrictions
/// receiver re-reads the bundle (BaseActivity.java:140-146). Screens that
/// show one watch `UserDefaults.didChangeNotification`, which iOS posts for
/// a managed configuration change too.
enum ZinSettings {

    /// Where preferences and the managed configuration are read. The app's
    /// `@AppStorage` writes `.standard`; tests swap in a suite of their own.
    static var store: UserDefaults = .standard

    private typealias Key = SystemEnums.Settings.Key
    private typealias Managed = SystemEnums.Settings.ManagedKey
    private typealias Default = SystemEnums.Settings

    // MARK: - Network

    /// `getHostname`: trimmed, managed or not.
    static var hostname: String {
        (managedString(Managed.hostname) ?? string(Key.hostname, Default.hostname))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `getPort`: a managed port is an integer.
    static var port: String {
        if let port = managedInt(Managed.port) { return String(port) }
        return string(Key.port, Default.port).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var ssl: Bool { managedBool(Managed.ssl) ?? bool(Key.ssl, Default.ssl) }

    /// `getEnablePolling`.
    static var automaticSync: Bool {
        managedBool(Managed.automaticSync) ?? bool(Key.automaticSync, Default.automaticSync)
    }

    /// `getPollingInterval`, in minutes: never under 15, however it was set.
    static var syncIntervalMinutes: Double {
        let minutes = managedInt(Managed.syncInterval).map(Double.init) ?? double(Key.syncInterval, Default.syncInterval)
        return max(minutes, Default.minimumSyncInterval)
    }

    // MARK: - Auto save and delete

    /// `isEnableAutoSave`.
    static var autoSave: Bool { managedBool(Managed.autoSave) ?? bool(Key.autoSave, Default.autoSave) }

    /// `isAutoDeleteEnabled`.
    static var autoDelete: Bool { managedBool(Managed.autoDelete) ?? bool(Key.autoDelete, Default.autoDelete) }

    /// 1 time expiry, 2 numeric limit. A managed type that is neither
    /// "time" nor "limit" is 0, under which nothing is deleted, as Android
    /// matches only those two (MessageManager.java:737-750).
    static var autoDeleteType: Int {
        if let managed = managedString(Managed.autoDeleteType) {
            switch managed {
            case "time": return 1
            case "limit": return 2
            default: return 0
            }
        }
        return int(Key.autoDeleteType, Default.autoDeleteType)
    }

    /// Days. A managed expiry is Android's "1d", "3d", "1w" or "1m"; any
    /// other is no cutoff, as `timeExpiryForType`'s -1 deletes nothing
    /// (MessageManager.java:781-793).
    static var expiryDays: Int {
        if let managed = managedString(Managed.expiryTime) {
            switch managed {
            case "1d": return 1
            case "3d": return 3
            case "1w": return 7
            case "1m": return 30
            default: return 0
            }
        }
        return int(Key.expiryTime, Default.expiryTime)
    }

    /// The numeric limit, as the text the setting holds. Android reads the
    /// managed limit with getString although its restriction is an integer,
    /// so a managed number never reached it; either form is read here.
    static var messageLimit: String {
        managedString(Managed.messageLimit) ?? string(Key.messageLimit, Default.messageLimit)
    }

    // MARK: - Sending

    /// `getCompression`.
    static var compressImage: Bool {
        managedBool(Managed.compressImage) ?? bool(Key.compressImage, Default.compressImage)
    }

    /// `getCompressionQuality`, percent: anything outside 0…100 is the
    /// default.
    static var compressPercent: Double {
        let percent = managedInt(Managed.compressPercent).map(Double.init) ?? double(Key.compressPercent, Default.compressPercent)
        return (0...100).contains(percent) ? percent : Default.compressPercent
    }

    // MARK: - Message Sending Options

    // Preferences only: Android's restrictions schema has no key for these
    // three (app_restrictions.xml, AMSLibController.java:52-72), so no
    // managed configuration can set them.

    /// `getMaxUploadRetries` (AMSLibController.java:432-447): upload passes
    /// that get nothing more up before the stuck attachments are skipped
    /// and the message posted anyway.
    static var maxUploadRetries: Int { retries(Key.maxUploadRetries, Default.maxUploadRetries) }

    /// `getMaxSendRetries` (:451-466): failed attempts a message gets before
    /// it is marked failed and waits for the user's Retry.
    static var maxSendRetries: Int { retries(Key.maxSendRetries, Default.maxSendRetries) }

    /// `getSkipAttachments` (:470-472): every message goes without waiting
    /// for its attachments to upload.
    static var alwaysSkipAttachments: Bool { bool(Key.alwaysSkipAttachments, Default.alwaysSkipAttachments) }

    /// A retry count as Android reads its EditTextPreference: the stored
    /// text through `Integer.parseInt`, and the default for text that isn't
    /// an int, or is negative.
    private static func retries(_ key: String, _ fallback: String) -> Int {
        let fallbackValue = Int(fallback) ?? 0
        guard let text = store.string(forKey: key) else { return fallbackValue }
        guard let value = Int32(text), value >= 0 else { return fallbackValue }
        return Int(value)
    }

    // MARK: - Display

    // Preferences only, as on Android: its settings screen registers both
    // keys (SettingsFragment.java:81-82), but neither is in its restrictions
    // map or schema (AMSLibController.java:100-125, app_restrictions.xml), so
    // no managed configuration can set them. Read as each list card is
    // drawn, so a change applies the next time one renders.

    /// `getEmbeddedListAsConcertina` (AMSLibController.java:477-481): a list
    /// card whose template asks for a table — embedded or on its own
    /// screen — is drawn as a concertina. Only "concertina" does; any other
    /// value is the table.
    static var listsAsConcertina: Bool {
        string(Key.listTableLayout, Default.listTableLayout) == SystemEnums.Settings.ListTableLayout.concertina.rawValue
    }

    /// `getConcertinaOpenAll` (:485-487): every concertina section open, any
    /// number of them staying open; off, one at a time.
    static var concertinaOpenAll: Bool { bool(Key.concertinaOpenAll, Default.concertinaOpenAll) }

    /// Whether a popup choice group spans its row, as Android's spinner
    /// does, rather than drawing as the compact menu (`ZinPopupChoices`).
    static var fullWidthPopups: Bool {
        managedBool(Managed.fullWidthPopups) ?? bool(Key.fullWidthPopups, Default.fullWidthPopups)
    }

    // MARK: - Logging

    static var remoteLogging: Bool {
        managedBool(Managed.remoteLogging) ?? bool(Key.remoteLogging, Default.remoteLogging)
    }

    static var debugLogging: Bool {
        managedBool(Managed.debugLogging) ?? bool(Key.debugLogging, Default.debugLogging)
    }

    static var httpLogging: Bool {
        managedBool(Managed.httpLogging) ?? bool(Key.httpLogging, Default.httpLogging)
    }

    // MARK: - Managed configuration

    /// The configuration the device's MDM delivered, empty when there is
    /// none: Android's `getApplicationRestrictions()` (:90-93).
    static var managed: [String: Any] {
        store.dictionary(forKey: SystemEnums.Settings.managedConfigurationKey) ?? [:]
    }

    /// Whether the configuration sets one of `keys`, whatever it sets it
    /// to: Android's `hasRestrictionForPref` (:126-131), which is what
    /// greys a row out on its settings screen.
    static func isManaged(_ keys: [String]) -> Bool {
        managedValue(keys) != nil
    }

    private static func managedValue(_ keys: [String]) -> Any? {
        let config = managed
        for key in keys {
            if let value = config[key] { return value }
        }
        return nil
    }

    /// A managed value as a Bool. A plist delivers `<true/>`, a number or,
    /// from some consoles, text; one that reads as none of them is left to
    /// the preference.
    static func managedBool(_ keys: [String]) -> Bool? {
        switch managedValue(keys) {
        case let value as Bool:
            return value
        case let value as NSNumber:
            return value.boolValue
        case let value as String:
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        default:
            return nil
        }
    }

    static func managedInt(_ keys: [String]) -> Int? {
        switch managedValue(keys) {
        case let value as Int:
            return value
        case let value as NSNumber:
            return value.intValue
        case let value as String:
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            return nil
        }
    }

    static func managedString(_ keys: [String]) -> String? {
        switch managedValue(keys) {
        case let value as String:
            return value
        case let value as NSNumber:
            return value.stringValue
        default:
            return nil
        }
    }

    // MARK: - Preferences

    /// A stored preference, or the default when none is stored. Through
    /// UserDefaults' own conversions, so a launch argument's "YES" or "60"
    /// reads as @AppStorage reads it.
    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        store.object(forKey: key) == nil ? fallback : store.bool(forKey: key)
    }

    private static func double(_ key: String, _ fallback: Double) -> Double {
        store.object(forKey: key) == nil ? fallback : store.double(forKey: key)
    }

    private static func int(_ key: String, _ fallback: Int) -> Int {
        store.object(forKey: key) == nil ? fallback : store.integer(forKey: key)
    }

    private static func string(_ key: String, _ fallback: String) -> String {
        store.string(forKey: key) ?? fallback
    }

    // MARK: - First visit to Settings

    /// Android's settings screen saves each preference's XML default the
    /// first time it is built, so two settings change then: Auto Save, off
    /// until that visit, turns on, and Auto Delete, on until it, turns off
    /// (SettingsFragment.java:38; preferences.xml:126-143). Only a setting
    /// never stored is written.
    static func applyFirstVisitDefaults() {
        if store.object(forKey: Key.autoSave) == nil {
            store.set(Default.firstVisitAutoSave, forKey: Key.autoSave)
        }
        if store.object(forKey: Key.autoDelete) == nil {
            store.set(Default.firstVisitAutoDelete, forKey: Key.autoDelete)
        }
    }
}
