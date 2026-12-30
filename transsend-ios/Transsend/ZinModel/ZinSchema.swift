//
//  ZinSchema.swift
//  Transsend iOS
//
//  The persistence schema, pinned to an explicit version, plus the container
//  that opens it.
//

import Foundation
import SwiftData

/// Version 1 of the on-disk schema: the shape already shipped to devices.
///
/// Nothing changes for existing installs — SwiftData compares the models on
/// disk against these, not the version label — but pinning it now gives later
/// model changes somewhere to hang a migration stage. Retrofitting a version
/// after an unversioned change has shipped means guessing what users have.
///
/// When the models next change: add a `ZinSchemaV2` and a `MigrationStage`
/// describing the step, rather than editing this.
enum ZinSchemaV1: VersionedSchema {

    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [ZinMessage.self, ZinTemplate.self, ZinMessageView.self, ZinList.self]
    }
}

enum ZinMigrationPlan: SchemaMigrationPlan {

    static var schemas: [any VersionedSchema.Type] { [ZinSchemaV1.self] }

    /// Empty while there is only one version. Each future schema gets a stage
    /// here — `.lightweight` when SwiftData can infer the change (a new
    /// optional property, or one with a default; a removed property), and
    /// `.custom` when it can't: renames, type changes, new non-optional
    /// properties, or uniqueness constraint changes.
    static var stages: [MigrationStage] { [] }
}

enum ZinStore {

    /// Open the local store, recovering rather than trapping when it can't be
    /// opened.
    ///
    /// `.modelContainer(for:)` builds the container or crashes, so a migration
    /// SwiftData can't resolve would be a launch loop for every user, with
    /// delete-and-reinstall as the only escape.
    ///
    /// When the file can't be opened it is moved aside and a fresh store takes
    /// its place, so the next launch is clean instead of failing the same way
    /// forever. Note that `resetLocalData()` cannot substitute for this: it
    /// deletes rows through a `ModelContext`, and this failure happens when the
    /// file is opened, before any row is read. An empty store with a stale
    /// schema still won't open.
    ///
    /// Returns the container and, when the on-disk store couldn't be opened, a
    /// message to show the user.
    static func makeContainer() -> (container: ModelContainer, failure: String?) {

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        // No explicit URL: the default location is where existing installs
        // already have their data, and naming one would orphan it.
        let configuration = ModelConfiguration(schema: schema)

        func open() throws -> ModelContainer {
            try ModelContainer(for: schema,
                               migrationPlan: ZinMigrationPlan.self,
                               configurations: configuration)
        }

        do {
            return (try open(), nil)
        } catch {

            // Log the error itself, not `localizedDescription` — Core Data
            // migration errors put the useful detail in userInfo and the
            // localized string is generic.
            ZinUrl.logglyLog(level: "error",
                             message: "Local store could not be opened: \(error)")

            if quarantineStore(at: configuration.url), let fresh = try? open() {
                return (fresh, """
                    The data stored on this device could not be opened, so it has \
                    been set aside and the app has started with empty storage. \
                    Sign in and sync to download templates, lists and messages again.

                    Nothing was deleted. Please report this.
                    """)
            }

            // Couldn't set the file aside, or a fresh store won't open either.
            // Memory-only keeps the app usable for this session and leaves the
            // file untouched for a later build to recover.
            let message = """
                The data stored on this device could not be opened, so the app is \
                running with temporary storage — anything downloaded or entered now \
                will be lost when you quit.

                Your existing data has not been deleted. Please report this.
                """

            if let fallback = try? ModelContainer(for: schema,
                                                  configurations: ModelConfiguration(schema: schema,
                                                                                     isStoredInMemoryOnly: true)) {
                return (fallback, message)
            }

            // Nothing can be opened at all, on disk or in memory; there is no
            // app without a container.
            fatalError("Unable to create any model container: \(error)")
        }
    }

    /// UserDefaults flag: `markLegacyIncoming` has run against this store.
    private static let legacyIncomingMarkedKey = "LegacyIncomingMarked"

    /// UserDefaults flag: `markLegacyIncoming` has told the received tasks
    /// by their 2.03 mark (`isLegacyDownload`). Apart from the flag above
    /// because test builds ran that pass before it had this rule: the rule
    /// is exact, so it can run where the pass already has, and the rest of
    /// the pass can't.
    private static let legacyDownloadsMarkedKey = "LegacyDownloadsMarked"

    /// Whether a stored row is a received task as 2.03 and every release
    /// before it stored one: every download stamped `replyToId` with the
    /// message's own id (6dec180 ZinData.swift:827, as far back as
    /// 1605942), and nothing else ever wrote it — a message composed there
    /// had none (ZinMessage.init), a reply was the task itself filled in and
    /// sent back, and a send minted a new `externalId` before posting. So a
    /// row naming itself is a download no send has touched — the gateway
    /// files a post under the id it carries (MessageActions.scala:88-89),
    /// never the task's. Never true of a row this build writes: a download
    /// has no reply link, as on Android (DownloadMessagesAction.java:295),
    /// and a reply, resend or partial copy has an id of its own.
    static func isLegacyDownload(_ message: ZinMessage) -> Bool {
        !message.replyToId.isEmpty && message.replyToId == message.externalId
    }

    /// A stored row an older build downloaded, as the received task a
    /// download now stores (`ZinData.applyDownload`): incoming, with no
    /// reply link — the self-reference would otherwise read as a reply,
    /// ride out on a partial send's copy, and have Auto Delete On Reply
    /// take the task once that copy is sent — and the token a download
    /// takes when the server sends none (DownloadMessagesAction.java:263).
    private static func adoptAsReceived(_ message: ZinMessage) {
        message.incoming = true
        message.replyToId = ""
        if message.token.isEmpty { message.token = message.externalId }
    }

    /// The external id every message composed on this device carried until
    /// each draft got an id of its own (a0db318). Builds before d9ca65b also
    /// minted a UUID token for such a draft on its first save, so a token
    /// alone doesn't prove a row came from the server; this id proves it
    /// didn't — the server never issues it.
    static let legacyComposeId = "NEW ID"

    /// Tell the received tasks an older build stored apart from local drafts,
    /// once, before anything reads them.
    ///
    /// Until `ZinMessage.incoming` existed the two were told apart by the wire
    /// status, which the gateway clears — so every downloaded task on the
    /// device reads as a draft: editable, no Reply, never purged. A stored row
    /// came from the server when it has never been queued or sent from here
    /// and is neither a reply nor a resend (both name their original), and
    /// either carries a status the server stamped or carries a token: the
    /// gateway always sends one, and older builds composed with none — except
    /// the oldest, whose drafts are known by `legacyComposeId` instead. That
    /// is also why this runs once: a draft composed from now on has a token.
    ///
    /// Before any of that, a row the 2.03-and-earlier download stamped as its
    /// own reply (`isLegacyDownload`) is a received task, whatever its status
    /// or token: that stamp is the one thing those builds stored that says
    /// so, and read as a reply link it made every such task a draft. Being
    /// exact, it runs under a flag of its own, so where the rest has already
    /// run it still does.
    ///
    /// The same pass gives the rest the token Android would have given them.
    /// A received task stored without one takes its own id, as a download now
    /// does; a reply draft its original's id, which is that task's token; an
    /// unsent compose a fresh one. Anything already queued or sent keeps what
    /// the server was sent.
    ///
    /// Only against the store on disk: the in-memory fallback is thrown away
    /// at quit, and marking it done there would skip the real store when it
    /// next opens.
    @MainActor
    static func markLegacyIncoming(in container: ModelContainer, defaults: UserDefaults = .standard) {
        let heuristicsDone = defaults.bool(forKey: legacyIncomingMarkedKey)
        guard !(heuristicsDone && defaults.bool(forKey: legacyDownloadsMarkedKey)),
              !container.configurations.contains(where: { $0.isStoredInMemoryOnly }) else { return }
        let context = container.mainContext
        // Unread means untouched: leave the flags for the next launch to retry.
        guard let messages = try? context.fetch(FetchDescriptor<ZinMessage>()) else { return }

        for message in messages {
            let unsent = message.sendState == .none && !message.fullySent && message.pendingRequest == nil
            guard unsent, !message.incoming else { continue }
            if isLegacyDownload(message) {
                adoptAsReceived(message)
                continue
            }
            guard !heuristicsDone else { continue }
            let composedHere = !message.replyToId.isEmpty || !message.resendOfId.isEmpty
                || message.externalId == legacyComposeId
            if !composedHere && (message.status != .newMessage || !message.token.isEmpty) {
                message.incoming = true
                if message.token.isEmpty { message.token = message.externalId }
            } else if message.token.isEmpty {
                message.token = message.replyToId.isEmpty ? UUID().uuidString.lowercased() : message.replyToId
            }
        }

        do {
            try context.save()
            defaults.set(true, forKey: legacyIncomingMarkedKey)
            defaults.set(true, forKey: legacyDownloadsMarkedKey)
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Marking stored received messages failed: \(error)")
        }
    }

    /// UserDefaults flag: `restorePartiallySentMessages` has run against this
    /// store.
    private static let partialSendsRestoredKey = "PartialSendsRestored"

    /// Put back, once, the messages an older build's partial send left
    /// stranded.
    ///
    /// Before partial sends posted a copy (`ZinMessage.isPartialCopy`), a
    /// set-value that didn't send the full message posted the message
    /// itself, and its confirmation left it `.sent` without `fullySent`: not
    /// a draft, so not editable, and not sent, so no Send, Resend or Retry —
    /// nothing in the UI could move it on. On Android the message a partial
    /// send starts from is untouched and stays what it was
    /// (`createPartialMessage`, CardManager.java:448-458), so it goes back to
    /// being unsent: a draft to finish and Send, or for one that came from
    /// the server, the received task (IN) its Reply answers
    /// (`restoreUnsentOriginal`). Only this build makes copies, so no other
    /// row is `.sent` without being fully sent. One still in the outbox is
    /// put back the same way when its send is confirmed (`ZinData.settle`).
    ///
    /// After `markLegacyIncoming`, which reads an unsent row with a server
    /// status as received: these carry the one their confirmed send stamped,
    /// and were composed or edited here.
    ///
    /// Only against the store on disk, as `markLegacyIncoming`.
    @MainActor
    static func restorePartiallySentMessages(in container: ModelContainer, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: partialSendsRestoredKey),
              !container.configurations.contains(where: { $0.isStoredInMemoryOnly }) else { return }
        let context = container.mainContext
        // Unread means untouched: leave the flag for the next launch to retry.
        guard let messages = try? context.fetch(FetchDescriptor<ZinMessage>()) else { return }

        for message in messages where message.sendState == .sent && !message.fullySent && !message.isPartialCopy {
            restoreUnsentOriginal(message, among: messages)
        }

        do {
            try context.save()
            defaults.set(true, forKey: partialSendsRestoredKey)
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Restoring partially sent messages failed: \(error)")
        }
    }

    /// A message an older build's partial send posted itself rather than a
    /// copy, put back to what Android's untouched original is
    /// (`createPartialMessage`, CardManager.java:448-458): unsent.
    ///
    /// One that came from the server goes back to being that received task.
    /// 2.03 answered a task by filling in and sending the task itself, under
    /// an id minted for the post, so what the task was survives only as the
    /// reply link its download stamped (`isLegacyDownload`): the task's own
    /// id, which the server's cancellations, a re-delivery's dedupe and the
    /// Reply that now answers it all name. Unless another stored row already
    /// carries that id — then that row is the task and this one a reply to
    /// it, and it stays a draft. One composed here had no reply link, and is
    /// a draft again.
    static func restoreUnsentOriginal(_ message: ZinMessage, among messages: [ZinMessage]) {
        message.sendState = .none
        let taskId = message.replyToId
        guard !taskId.isEmpty,
              !messages.contains(where: { $0 !== message && $0.externalId == taskId }) else { return }
        message.externalId = taskId
        adoptAsReceived(message)
    }

    /// Delete the attachment files no stored message names, once, at launch.
    ///
    /// Files are only ever deleted with the message that owns them while the
    /// app runs (`ZinData.deleteMessages`), so this is what takes the rest: a
    /// photo retaken after its draft was saved, a copy whose message was never
    /// saved, the files a crash left written before their row was
    /// (`ZinMessage.moveInlineAttachmentsToFiles`). At launch nothing holds a
    /// message that isn't stored yet, so nothing unsaved can name one.
    ///
    /// Only against the store on disk, opened as it is: an in-memory fallback
    /// names none of the real rows' files, and a store that couldn't be read
    /// means nothing can be known to be unnamed.
    @MainActor
    static func sweepAttachmentFiles(in container: ModelContainer) {
        guard !container.configurations.contains(where: { $0.isStoredInMemoryOnly }),
              let messages = try? container.mainContext.fetch(FetchDescriptor<ZinMessage>()) else { return }
        ZinAttachmentFiles.removeUnreferenced(keeping: Set(messages.flatMap(\.attachmentFileNames)))
    }

    /// Move an unopenable store out of the way so a fresh one can be created in
    /// its place. Returns true when nothing is left behind that would block it.
    ///
    /// Renamed rather than deleted: the file is the only copy of anything not
    /// yet synced, and keeping it costs nothing. Only one quarantined
    /// generation is kept — an older one has already been superseded.
    private static func quarantineStore(at url: URL) -> Bool {

        let fileManager = FileManager.default

        // SQLite keeps its write-ahead log and shared memory alongside the
        // store. A leftover -wal next to a new, empty store is read as part of
        // it, so all three move together or none do.
        let companions = ["", "-wal", "-shm"]

        for suffix in companions {
            let live = URL(fileURLWithPath: url.path + suffix)
            let aside = URL(fileURLWithPath: url.path + suffix + SystemEnums.Attachments.quarantinedSuffix)

            do {
                try? fileManager.removeItem(at: aside)
                if fileManager.fileExists(atPath: live.path) {
                    try fileManager.moveItem(at: live, to: aside)
                }
            } catch {
                ZinUrl.logglyLog(level: "error",
                                 message: "Could not set aside \(live.lastPathComponent): \(error)")
                return false
            }
        }

        // The attachment files its rows name go with it: the fresh store
        // names none of them, and the launch sweep would take them all.
        // Not a reason to keep the old store in place if they can't move.
        let files = ZinAttachmentFiles.directory
        let filesAside = URL(fileURLWithPath: files.path + SystemEnums.Attachments.quarantinedSuffix, isDirectory: true)
        do {
            try? fileManager.removeItem(at: filesAside)
            if fileManager.fileExists(atPath: files.path) {
                try fileManager.moveItem(at: files, to: filesAside)
            }
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Could not set aside the attachment files: \(error)")
        }

        return true
    }
}
