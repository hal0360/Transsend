//
//  ZinAttachmentFiles.swift
//  Transsend iOS
//
//  The files behind messages' photos and signatures.
//

import Foundation

/// Where a message's attachment bytes live: one file each, under
/// Application Support, the row naming them (`ZinMessage.AttachmentFile`).
///
/// Android keeps its attachments as files and the data map holds their uri
/// (CardManager.java:433-446, MessageManager.java:488-513). Held inside the
/// SwiftData row instead, every photo of every draft was loaded with it, and
/// the message list's query loads every row.
///
/// Files are written once and never changed: each write is a new file under
/// a name of its own, so no two messages — nor a message and its reply or
/// resend, which share attachment uuids — ever share one, and deleting a
/// message's files can't take another's. Nothing is deleted while the app
/// runs except the files of a message whose deletion the store has saved;
/// a file nothing names any more (a photo retaken, a write whose row never
/// saved) goes at the next launch (`removeUnreferenced`).
enum ZinAttachmentFiles {

    /// The folder. Tests point it elsewhere.
    static var directory: URL = defaultDirectory

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent(SystemEnums.Attachments.directoryName, isDirectory: true)
    }

    static func url(of name: String) -> URL {
        directory.appendingPathComponent(name, isDirectory: false)
    }

    /// Write `data` to a new file and read it back: its name, or nil when
    /// either failed, with nothing of it left behind. Only a name returned
    /// here may stand in for the bytes.
    static func write(_ data: Data) -> String? {
        let name = UUID().uuidString.lowercased()
        let url = url(of: name)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            guard try Data(contentsOf: url) == data else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return name
        } catch {
            try? FileManager.default.removeItem(at: url)
            ZinUrl.logglyLog(level: "error", message: "Attachment file could not be written: \(error)")
            return nil
        }
    }

    /// The bytes of a file, or nil when it can't be read.
    static func read(_ name: String) -> Data? {
        do {
            return try Data(contentsOf: url(of: name))
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Attachment file \(name) could not be read: \(error)")
            return nil
        }
    }

    static func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: url(of: name).path)
    }

    /// Delete these files: only ever those of messages the store no longer
    /// has.
    static func delete(_ names: [String]) {
        for name in Set(names) {
            try? FileManager.default.removeItem(at: url(of: name))
        }
    }

    /// Every file in the folder that no stored message names. Run at launch
    /// only, before anything can be holding a message not yet saved, and
    /// only against the store on disk opened as it is.
    static func removeUnreferenced(keeping named: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where !named.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
