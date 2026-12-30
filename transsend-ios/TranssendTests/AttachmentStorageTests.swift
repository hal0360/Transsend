//
//  AttachmentStorageTests.swift
//  TranssendTests
//
//  A message's photos and signatures as Android keeps them: files beside the
//  message rather than bytes inside its row, kept once the message is sent so
//  it shows them and a resend uploads them again, and given up on — the
//  message posted without them — once they have failed to upload for
//  Attachment Upload Retries passes. Plus which of a message's uuids are the
//  server's STRINGs, decided per value, and a photo encoded once.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class AttachmentStorageTests: XCTestCase {

    // MARK: - Fixtures

    private static let signatureId = 44
    private static let photoId: Int32 = 9300
    /// A second photo on the root card: one taken for a reply.
    private static let replyPhotoId: Int32 = 9302
    private static let entryPhotoId: Int32 = 9301
    private static let entriesId: Int32 = 41

    private var containers: [ModelContainer] = []
    private var savedDirectory: URL!
    private var directory: URL!
    private var savedStore: UserDefaults!
    private var suite: UserDefaults!
    private var suiteName = ""

    override func setUp() async throws {
        try await super.setUp()
        savedDirectory = ZinAttachmentFiles.directory
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("attachments-\(UUID().uuidString)", isDirectory: true)
        ZinAttachmentFiles.directory = directory
        suiteName = "AttachmentStorageTests-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        savedStore = ZinSettings.store
        ZinSettings.store = suite
    }

    override func tearDown() async throws {
        ZinAttachmentFiles.directory = savedDirectory
        try? FileManager.default.removeItem(at: directory)
        ZinSettings.store = savedStore
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        edit(&pb)
        return pb
    }

    private func mediaField(_ id: Int32, _ label: String, order: Int32) -> Ams_Protos_Template.MediaField {
        var f = Ams_Protos_Template.MediaField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order
        f.type = .image
        return f
    }

    /// The Daily Timesheet with two photos on its root card and one on its
    /// child's, on a store of its own, and a ZinData over it.
    private func store(signedIn: Bool = false, url: URL? = nil) throws -> (ZinData, ModelContainer, Int64) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        containers.append(container)
        let context = container.mainContext
        let parent = try fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            pb.formCards[root].mediaFields.append(self.mediaField(Self.photoId, "Photo", order: 50))
            pb.formCards[root].mediaFields.append(self.mediaField(Self.replyPhotoId, "ReplyPhoto", order: 51))
        }
        let child = try fixture("Timesheet Hour Entry_proto.txt") { pb in
            pb.formCards[0].mediaFields.append(self.mediaField(Self.entryPhotoId, "EntryPhoto", order: 50))
        }
        if try context.fetchCount(FetchDescriptor<ZinTemplate>()) == 0 {
            for pb in [parent, child] {
                context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                           sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                           longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
            }
            try context.save()
        }
        let zinData = ZinData()
        zinData.isNowLogIn = signedIn
        zinData.modelContext = context
        return (zinData, container, parent.externalNumericID)
    }

    private func open(_ message: ZinMessage, zinData: ZinData, creation: AMSTemplate.MessageCreation? = nil) throws -> AMSTemplate {
        let template = try XCTUnwrap(zinData.templateFor(numericId: message.numericTemplateId))
        template.creation = creation
        _ = template.load(message, zinData: zinData)
        template.owningMessage = message
        return template
    }

    private func media(_ id: Int, in template: AMSTemplate) throws -> AMSMediaField {
        try XCTUnwrap(template.fieldWithDataId(id) as? AMSMediaField)
    }

    private func item(_ id: Int32, _ string: String) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: .STRING, stringValue: string, stringArrayValue: [], intValue: 0,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func image(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 6)).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        }
    }

    private func png(_ color: UIColor) -> Data { image(color).pngData()! }

    private func files() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    private func stubGateway() {
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(StubGateway.self)
            StubGateway.reset()
        }
    }

    /// S3 as a test sees it: nothing there yet, and each upload recorded —
    /// or refused, for as long as `failing` says.
    private final class FakeS3 {
        var uploads: [(parent: String, uuid: String, data: Data)] = []
        var failing: (String) -> Bool = { _ in false }

        func storage() -> ZinData.AttachmentStorage {
            ZinData.AttachmentStorage(
                prepare: { _ in },
                exists: { _, _, _, _ in false },
                upload: { [unowned self] _, parent, uuid, data, _ in
                    if self.failing(uuid) { throw URLError(.timedOut) }
                    self.uploads.append((parent, uuid, data))
                })
        }
    }

    /// A message in the outbox with one queued photo in a file.
    private func queuedWithPhoto(_ externalId: String, in context: ModelContext, bytes: Data) throws -> ZinMessage {
        let m = ZinMessage(externalId: externalId, numericTemplateId: 1, token: "tok", status: .newMessage)
        m.pendingRequest = Data([0x0a, 0x00])
        m.pendingFullSend = true
        m.sendState = .queued
        m.setPendingAttachments([StoredAttachment(externalId: "photo-1", type: .image, mimeType: "image/jpeg", data: bytes, inline: false)])
        context.insert(m)
        try context.save()
        return m
    }

    // MARK: - Bytes in files, not the row (F7)

    /// A draft's photo is written to a file of its own, read back, and the
    /// row keeps only its name; the store read afresh finds the bytes there
    /// and the draft reopens showing the photo.
    func testADraftsPhotoLivesInAFileNotItsRow() throws {
        let (zinData, container, id) = try store()
        let draft = ZinMessage(externalId: "d", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(draft, zinData: zinData, creation: .compose)
        try media(Int(Self.photoId), in: form).capture(image: image(.red))

        draft.saveDraftItems(template: form, zinData: zinData)
        zinData.safeDraft(message: draft)

        XCTAssertTrue(draft.storedAttachments.isEmpty, "no bytes in the row")
        let ref = try XCTUnwrap(draft.storedAttachmentFiles.first)
        XCTAssertEqual(draft.storedAttachmentFiles.count, 1)
        XCTAssertEqual(files(), [ref.fileName])
        XCTAssertEqual(try Data(contentsOf: ZinAttachmentFiles.url(of: ref.fileName)).count, ref.byteCount)

        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertTrue(reread.storedAttachments.isEmpty)
        XCTAssertEqual(reread.storedAttachmentFiles, draft.storedAttachmentFiles)
        let reopened = try open(reread, zinData: zinData)
        XCTAssertNotNil(try media(Int(Self.photoId), in: reopened).capturedImage)

        // Saved again, the photo keeps its file: nothing is written twice.
        reread.saveDraftItems(template: reopened, zinData: zinData)
        XCTAssertEqual(reread.storedAttachmentFiles.map(\.fileName), [ref.fileName])
        XCTAssertEqual(files(), [ref.fileName])
    }

    /// A row an older build stored with its bytes inline still opens with
    /// them, and moves them to files as it does — each written and read back
    /// before the row lets go of it.
    func testALegacyRowIsReadAndMovesItsBytesToFilesWhenOpened() throws {
        let (zinData, container, id) = try store()
        let context = container.mainContext
        let photo = png(.green)
        let queuedPhoto = png(.blue)
        let draft = ZinMessage(externalId: "legacy", numericTemplateId: id, token: "t", status: .newMessage)
        draft.items = [item(Self.photoId, "p1")]
        draft.storedAttachments = [StoredAttachment(externalId: "p1", type: .image, mimeType: "image/png", data: photo, inline: false)]
        let queued = ZinMessage(externalId: "legacy-q", numericTemplateId: id, token: "t", status: .newMessage)
        queued.items = [item(Self.photoId, "q1")]
        queued.sendState = .queued
        queued.pendingAttachments = [QueuedAttachment(externalId: "q1", mimeType: "image/jpeg", data: queuedPhoto, isImageOrSignature: true)]
        context.insert(draft)
        context.insert(queued)
        try context.save()
        XCTAssertTrue(files().isEmpty)

        let form = try open(draft, zinData: zinData)
        XCTAssertNotNil(try media(Int(Self.photoId), in: form).capturedImage)
        XCTAssertTrue(draft.storedAttachments.isEmpty)
        XCTAssertEqual(draft.storedAttachmentsWithBytes.map(\.data), [photo])

        let queuedForm = try open(queued, zinData: zinData)
        XCTAssertNotNil(try media(Int(Self.photoId), in: queuedForm).capturedImage, "shown while it waits")
        XCTAssertTrue(queued.pendingAttachments.isEmpty)
        XCTAssertEqual(queued.pendingAttachmentsWithBytes.map(\.data), [queuedPhoto])
        XCTAssertEqual(queued.pendingAttachmentFiles.first?.isImageOrSignature, true)

        try context.save()
        XCTAssertEqual(files().count, 2)
        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first { $0.externalId == "legacy" })
        XCTAssertTrue(reread.storedAttachments.isEmpty)
        XCTAssertEqual(reread.storedAttachmentsWithBytes.map(\.data), [photo])
    }

    /// Killed after the files were written but before the row was saved:
    /// the row is as it was, its bytes inline, and opens and moves them
    /// again; the next launch's sweep takes the files the first try left.
    /// A file that can't be written leaves the bytes where they are.
    func testACrashMidMoveLosesNothing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("crash.store")
        let photo = png(.orange)

        let id: Int64
        do {
            let (_, container, templateId) = try store(url: url)
            id = templateId
            let row = ZinMessage(externalId: "legacy", numericTemplateId: id, token: "t", status: .newMessage)
            row.items = [item(Self.photoId, "p1")]
            row.storedAttachments = [StoredAttachment(externalId: "p1", type: .image, mimeType: "image/png", data: photo, inline: false)]
            container.mainContext.insert(row)
            try container.mainContext.save()
        }

        // The move, and no save: the process dies here.
        let orphans: Set<String>
        do {
            let (_, container, _) = try store(url: url)
            let unsaved = ModelContext(container)
            unsaved.autosaveEnabled = false
            let row = try XCTUnwrap(unsaved.fetch(FetchDescriptor<ZinMessage>()).first)
            row.moveInlineAttachmentsToFiles()
            XCTAssertTrue(row.storedAttachments.isEmpty)
            orphans = files()
            XCTAssertEqual(orphans.count, 1)
        }

        let (zinData, container, _) = try store(url: url)
        let row = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(row.storedAttachments.map(\.data), [photo], "the row still has its bytes")
        XCTAssertTrue(row.storedAttachmentFiles.isEmpty)
        let form = try open(row, zinData: zinData)
        XCTAssertNotNil(try media(Int(Self.photoId), in: form).capturedImage)
        try container.mainContext.save()
        let kept = Set(row.attachmentFileNames)
        XCTAssertEqual(kept.count, 1)
        XCTAssertTrue(kept.isDisjoint(with: orphans))

        ZinStore.sweepAttachmentFiles(in: container)
        XCTAssertEqual(files(), kept, "the first try's file goes, the row's stays")
        XCTAssertEqual(row.storedAttachmentsWithBytes.map(\.data), [photo])

        // Nowhere to write: the bytes stay in the row.
        let blocked = directory.appendingPathComponent("blocked")
        try Data([1]).write(to: blocked)
        ZinAttachmentFiles.directory = blocked.appendingPathComponent("files", isDirectory: true)
        let stuck = ZinMessage(externalId: "stuck", numericTemplateId: id, token: "t", status: .newMessage)
        stuck.storedAttachments = [StoredAttachment(externalId: "p2", type: .image, mimeType: "image/png", data: photo, inline: false)]
        container.mainContext.insert(stuck)
        stuck.moveInlineAttachmentsToFiles()
        XCTAssertEqual(stuck.storedAttachments.map(\.data), [photo])
        XCTAssertTrue(stuck.storedAttachmentFiles.isEmpty)
        stuck.setStoredAttachments([StoredAttachment(externalId: "p3", type: .image, mimeType: "image/png", data: photo, inline: false)])
        XCTAssertEqual(stuck.storedAttachments.map(\.externalId), ["p3"], "a save that can't file keeps the bytes inline")
    }

    /// A message's files go with it — swiped away, purged, or by Reset Local
    /// Data — and only once the store has saved the deletion; another
    /// message's stay.
    func testAMessagesFilesGoWithIt() throws {
        let (zinData, container, id) = try store()
        let context = container.mainContext
        func message(_ externalId: String) throws -> ZinMessage {
            let m = ZinMessage(externalId: externalId, numericTemplateId: id, token: "t", status: .newMessage)
            m.setStoredAttachments([StoredAttachment(externalId: "p-\(externalId)", type: .image, mimeType: "image/png",
                                                     data: png(.red), inline: false)])
            context.insert(m)
            try context.save()
            return m
        }
        let swiped = try message("swiped")
        let cancelled = try message("cancelled")
        let kept = try message("kept")
        let keptFiles = Set(kept.attachmentFileNames)
        XCTAssertEqual(files().count, 3)

        let swipedFiles = Set(swiped.attachmentFileNames)
        zinData.deleteDataItem(itm: swiped)
        XCTAssertTrue(files().isDisjoint(with: swipedFiles))
        XCTAssertEqual(files().count, 2)

        cancelled.cancelled = true
        let cancelledFiles = Set(cancelled.attachmentFileNames)
        zinData.purgeCompletedMessages()
        XCTAssertTrue(files().isDisjoint(with: cancelledFiles))
        XCTAssertEqual(files(), keptFiles)

        XCTAssertNil(zinData.resetLocalData())
        XCTAssertTrue(files().isEmpty)
    }

    /// A task the server cancels takes its files with it: at once when no
    /// screen shows it, and when the last screen lets go when one does.
    func testACancelledTasksFilesGoWithIt() throws {
        let (zinData, container, id) = try store()
        let context = container.mainContext
        func task(_ externalId: String) throws -> ZinMessage {
            let m = ZinMessage(externalId: externalId, numericTemplateId: id, token: externalId, status: .newMessage)
            m.incoming = true
            m.setStoredAttachments([StoredAttachment(externalId: "sig-\(externalId)", type: .signature, mimeType: "image/png",
                                                     data: png(.black), inline: true)])
            context.insert(m)
            try context.save()
            return m
        }
        let hidden = try task("hidden")
        let shown = try task("shown")
        let hiddenFiles = Set(hidden.attachmentFileNames)
        let shownFiles = Set(shown.attachmentFileNames)
        XCTAssertEqual(files(), hiddenFiles.union(shownFiles))

        zinData.beginDisplaying(shown)
        var response = Ams_Protos_DownloadMessagesResponse()
        response.canceledMessageIds = ["hidden", "shown"]
        try zinData.applyDownload(response)
        XCTAssertEqual(files(), shownFiles, "the shown task's stay while its screen holds it")

        zinData.endDisplaying(shown)
        XCTAssertTrue(files().isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<ZinMessage>()).isEmpty)
    }

    /// A store written before the attachment files existed opens in place,
    /// its inline bytes intact and read.
    func testAStoreFromBeforeAttachmentFilesOpensInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("old.store")

        do {
            let schema = Schema(versionedSchema: PreAttachmentFilesSchema.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let row = PreAttachmentFilesSchema.ZinMessage(externalId: "old")
            row.storedAttachments = [StoredAttachment(externalId: "s1", type: .image, mimeType: "image/png", data: Data([7, 8]), inline: false)]
            row.pendingAttachments = [QueuedAttachment(externalId: "a1", mimeType: "image/jpeg", data: Data([9]), isImageOrSignature: true)]
            old.mainContext.insert(row)
            try old.mainContext.save()
        }

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, migrationPlan: ZinMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let row = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(row.externalId, "old")
        XCTAssertTrue(row.storedAttachmentFiles.isEmpty)
        XCTAssertTrue(row.pendingAttachmentFiles.isEmpty)
        XCTAssertTrue(row.serverAttachmentIds.isEmpty)
        XCTAssertTrue(row.heldMediaStringIds.isEmpty)
        XCTAssertEqual(row.storedAttachmentsWithBytes.map(\.data), [Data([7, 8])])
        XCTAssertEqual(row.pendingAttachmentsWithBytes.map(\.data), [Data([9])])

        row.moveInlineAttachmentsToFiles()
        try container.mainContext.save()
        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(reread.storedAttachmentFiles.count, 1)
        XCTAssertEqual(reread.pendingAttachmentFiles.count, 1)
        XCTAssertEqual(reread.storedAttachmentsWithBytes.map(\.data), [Data([7, 8])])
    }

    // MARK: - A sent message keeps its photos (F5)

    /// Sent, the photo stays with the message: shown when it is reopened,
    /// and — as Android's resend marks the copied attachments PENDING
    /// (CardManager.java:141-146) — uploaded again under the resend's id.
    func testASentMessageKeepsItsPhotoAndAResendUploadsItAgain() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(200, Data()))
        let (zinData, container, id) = try store(signedIn: true)
        let s3 = FakeS3()
        zinData.attachmentStorage = s3.storage()

        let message = ZinMessage(externalId: "m", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(message, zinData: zinData, creation: .compose)
        try media(Int(Self.photoId), in: form).capture(image: image(.red))
        let photoId = try XCTUnwrap(try media(Int(Self.photoId), in: form).attachmentId)
        XCTAssertEqual(ZinMessageSend.sendFull(root: form, message: message, location: nil, zinData: zinData), .sent)
        for _ in 0..<500 where message.sendState != .sent {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(message.sendState, .sent)
        XCTAssertEqual(s3.uploads.map(\.uuid), [photoId])
        XCTAssertTrue(message.pendingAttachmentFiles.isEmpty)
        XCTAssertEqual(message.storedAttachmentFiles.map(\.externalId), [photoId])
        XCTAssertEqual(files().count, 1)

        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        let sentView = try open(reread, zinData: zinData)
        XCTAssertFalse(sentView.messageEditable)
        XCTAssertNotNil(try media(Int(Self.photoId), in: sentView).capturedImage, "the sent photo shows")

        // ZinTemplateDetailView.startResend.
        let duplicate = ZinMessage(externalId: "dup", numericTemplateId: id, token: "t", status: .newMessage)
        duplicate.items = message.items
        duplicate.copyAttachments(forResendOf: message)
        duplicate.resendOfId = message.externalId
        duplicate.wasResent = true
        let resend = try open(duplicate, zinData: zinData, creation: .resend)
        XCTAssertNotNil(try media(Int(Self.photoId), in: resend).capturedImage)
        XCTAssertEqual(ZinMessageSend.sendFull(root: resend, message: duplicate, location: nil, zinData: zinData), .sent)
        for _ in 0..<500 where duplicate.sendState != .sent {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(duplicate.sendState, .sent)
        XCTAssertEqual(s3.uploads.count, 2)
        XCTAssertEqual(s3.uploads.last?.uuid, photoId)
        XCTAssertEqual(s3.uploads.last?.parent, duplicate.externalId, "under the resend's own id")
        XCTAssertEqual(s3.uploads.last?.data, s3.uploads.first?.data)
        XCTAssertTrue(Set(duplicate.attachmentFileNames).isDisjoint(with: message.attachmentFileNames), "its own copy")
    }

    /// A partial send's copy files the photos it sends apart from the draft
    /// it copies. Delivered, it is purged and its files go with it, while
    /// the draft's stay and the draft still opens showing its photo.
    func testAPartialCopyFilesItsOwnPhotos() throws {
        let (zinData, container, id) = try store()
        let context = container.mainContext
        let draft = ZinMessage(externalId: "d", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(draft, zinData: zinData, creation: .compose)
        try media(Int(Self.photoId), in: form).capture(image: image(.red))
        draft.saveDraftItems(template: form, zinData: zinData)
        zinData.safeDraft(message: draft)
        let draftFiles = Set(draft.attachmentFileNames)
        XCTAssertEqual(draftFiles.count, 1)

        XCTAssertEqual(ZinMessageSend.sendPartialCopy(root: form, message: draft, location: nil, zinData: zinData), .stayed)
        let copy = try XCTUnwrap(context.fetch(FetchDescriptor<ZinMessage>()).first { $0.isPartialCopy })
        XCTAssertEqual(copy.pendingAttachmentFiles.count, 1)
        XCTAssertTrue(Set(copy.attachmentFileNames).isDisjoint(with: draftFiles), "its own file")

        // Delivered (ZinData.settle), then purged as every delivered copy is.
        copy.sendState = .sent
        copy.keepSentAttachments()
        zinData.purgeCompletedMessages()
        XCTAssertEqual(files(), draftFiles)
        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(reread.externalId, "d")
        XCTAssertNotNil(try media(Int(Self.photoId), in: try open(reread, zinData: zinData)).capturedImage)
    }

    /// A send an older build queued, its bytes in the row, is kept once
    /// confirmed — in a file, not the row the message list loads.
    func testALegacyQueuedSendIsFiledOnceSent() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(200, Data()))
        let (zinData, container, _) = try store(signedIn: true)
        let s3 = FakeS3()
        zinData.attachmentStorage = s3.storage()
        let bytes = png(.green)
        let legacy = ZinMessage(externalId: "legacy", numericTemplateId: 1, token: "tok", status: .newMessage)
        legacy.pendingRequest = Data([0x0a, 0x00])
        legacy.pendingFullSend = true
        legacy.sendState = .queued
        legacy.pendingAttachments = [QueuedAttachment(externalId: "q1", mimeType: "image/jpeg", data: bytes, isImageOrSignature: true)]
        container.mainContext.insert(legacy)
        try container.mainContext.save()

        await zinData.flushOutbox()?.value
        XCTAssertEqual(legacy.sendState, .sent)
        XCTAssertEqual(s3.uploads.map(\.data), [bytes])
        XCTAssertTrue(legacy.pendingAttachments.isEmpty)
        XCTAssertTrue(legacy.storedAttachments.isEmpty, "no bytes left in the row")
        XCTAssertEqual(legacy.storedAttachmentFiles.map(\.externalId), ["q1"])
        XCTAssertEqual(legacy.storedAttachmentsWithBytes.map(\.data), [bytes])
    }

    // MARK: - Stuck attachments and the sending options (F6)

    /// Android's fallback (MessageSenderExtensions.kt:307-316): a pass that
    /// uploads nothing more counts, and once the count has reached
    /// Attachment Upload Retries the next failing pass posts the message
    /// without the stuck photo, leaving the flag set and the photo kept.
    func testStuckAttachmentsAreSkippedOnceTheUploadRetriesRunOut() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(200, Data()))
        let (zinData, container, _) = try store(signedIn: true)
        let s3 = FakeS3()
        s3.failing = { _ in true }
        zinData.attachmentStorage = s3.storage()
        let message = try queuedWithPhoto("q", in: container.mainContext, bytes: png(.red))
        message.retryCount = ZinSettings.maxUploadRetries - 1

        await zinData.flushOutbox()?.value
        XCTAssertEqual(StubGateway.hits("pm"), 0, "held back while retries remain")
        XCTAssertEqual(message.retryCount, ZinSettings.maxUploadRetries)
        XCTAssertEqual(message.sendState, .queued)
        XCTAssertFalse(message.skipAttachments)

        await zinData.flushOutbox()?.value
        XCTAssertEqual(StubGateway.hits("pm"), 1, "posted without the stuck photo")
        XCTAssertEqual(message.sendState, .sent)
        XCTAssertTrue(message.skipAttachments)
        XCTAssertTrue(s3.uploads.isEmpty)
        XCTAssertEqual(message.storedAttachmentsWithBytes.map(\.externalId), ["photo-1"], "kept, for a resend")
    }

    /// The count is read from the setting as Android parses it, so 0 posts
    /// on the first failing pass; and a photo whose file is gone is a
    /// failed upload, not one with nothing to send.
    func testTheUploadRetriesSettingAndAMissingFile() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(200, Data()))
        let (zinData, container, _) = try store(signedIn: true)
        let s3 = FakeS3()
        zinData.attachmentStorage = s3.storage()
        let message = try queuedWithPhoto("q", in: container.mainContext, bytes: png(.red))
        ZinAttachmentFiles.delete(message.attachmentFileNames)

        await zinData.flushOutbox()?.value
        XCTAssertEqual(StubGateway.hits("pm"), 0)
        XCTAssertEqual(message.retryCount, 1)

        suite.set("0", forKey: SystemEnums.Settings.Key.maxUploadRetries)
        let second = try queuedWithPhoto("q2", in: container.mainContext, bytes: png(.blue))
        s3.failing = { _ in true }
        await zinData.flushOutbox(only: second)?.value
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(second.sendState, .sent)
        XCTAssertTrue(second.skipAttachments)
    }

    /// Always Skip Attachments sets the message's flag on every send and
    /// posts without trying an upload (MessageSenderExtensions.kt:266-290).
    func testAlwaysSkipAttachmentsPostsWithoutUploading() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(200, Data()))
        let (zinData, container, _) = try store(signedIn: true)
        let s3 = FakeS3()
        zinData.attachmentStorage = s3.storage()
        suite.set(true, forKey: SystemEnums.Settings.Key.alwaysSkipAttachments)
        let message = try queuedWithPhoto("q", in: container.mainContext, bytes: png(.red))

        await zinData.flushOutbox()?.value
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(message.sendState, .sent)
        XCTAssertTrue(message.skipAttachments)
        XCTAssertTrue(s3.uploads.isEmpty)
    }

    /// Message Send Retries is the cap `setMessageStatusAfterError` reads; a
    /// message failed under a lower cap stays failed when it is raised, as
    /// SENT_FAILED waits for the user's Retry, while a row from before the
    /// cap existed (no count) is still retried.
    func testMessageSendRetriesIsTheCap() async throws {
        stubGateway()
        StubGateway.reply("pm", .status(500, Data()))
        let (zinData, container, _) = try store(signedIn: true)
        let context = container.mainContext
        suite.set("2", forKey: SystemEnums.Settings.Key.maxSendRetries)
        let message = try queuedWithPhoto("q", in: context, bytes: png(.red))
        message.setPendingAttachments([])
        message.retryCount = 2

        await zinData.flushOutbox()?.value
        XCTAssertEqual(message.retryCount, 3)
        XCTAssertEqual(message.sendState, .failed)

        suite.set("20", forKey: SystemEnums.Settings.Key.maxSendRetries)
        XCTAssertNil(zinData.flushOutbox(), "failed under the old cap, it waits for Retry")
        XCTAssertEqual(message.sendState, .failed)

        let legacy = try queuedWithPhoto("legacy", in: context, bytes: png(.blue))
        legacy.setPendingAttachments([])
        legacy.sendState = .failed
        await zinData.flushOutbox()?.value
        XCTAssertEqual(legacy.retryCount, 1)
        XCTAssertEqual(legacy.sendState, .queued)
    }

    /// The three settings as Android's getters read them: text through
    /// parseInt, anything else or a negative number the default.
    func testTheSendingOptionsReadAsAndroidReadsThem() {
        typealias Key = SystemEnums.Settings.Key
        XCTAssertEqual(ZinSettings.maxUploadRetries, 5)
        XCTAssertEqual(ZinSettings.maxSendRetries, 10)
        XCTAssertFalse(ZinSettings.alwaysSkipAttachments)
        for (text, expected) in [("3", 3), ("+4", 4), ("007", 7), ("0", 0), ("abc", 5), ("-1", 5), ("", 5), (" 2", 5), ("99999999999", 5)] {
            suite.set(text, forKey: Key.maxUploadRetries)
            XCTAssertEqual(ZinSettings.maxUploadRetries, expected, text)
        }
        suite.set(12, forKey: Key.maxSendRetries)
        XCTAssertEqual(ZinSettings.maxSendRetries, 12, "a launch argument's number")
        suite.set("x", forKey: Key.maxSendRetries)
        XCTAssertEqual(ZinSettings.maxSendRetries, 10)
        suite.set(true, forKey: Key.alwaysSkipAttachments)
        XCTAssertTrue(ZinSettings.alwaysSkipAttachments)
    }

    // MARK: - A capture is encoded once (F21)

    /// The first save encodes the photo and the field keeps those bytes, so
    /// later saves — the one before the camera, auto-save, the send — send
    /// them as they are; a new capture or a Clear drops them.
    func testACaptureIsEncodedOnce() throws {
        let (zinData, _, id) = try store()
        let message = ZinMessage(externalId: "m", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(message, zinData: zinData, creation: .compose)
        let photo = try media(Int(Self.photoId), in: form)
        photo.capture(image: image(.red))
        let token = photo.valueToken
        XCTAssertNil(photo.sourceAttachment)

        let first = try XCTUnwrap(message.saveItems(template: form, zinData: zinData).first)
        XCTAssertTrue(photo.sourceAttachment === first)
        XCTAssertEqual(photo.valueToken, token, "no value change")
        let second = try XCTUnwrap(message.saveItems(template: form, zinData: zinData).first)
        XCTAssertTrue(second === first, "sent as encoded, not compressed again")

        photo.capture(image: image(.blue))
        XCTAssertNil(photo.sourceAttachment)
        let third = try XCTUnwrap(message.saveItems(template: form, zinData: zinData).first)
        XCTAssertFalse(third === first)
        XCTAssertEqual(third.externalId, photo.attachmentId)
        photo.clearMedia()
        XCTAssertNil(photo.sourceAttachment)
    }

    // MARK: - Whose uuid it is, per value (F8, S15)

    /// A sent reply's photo copied from the received task stays the STRING
    /// Android's data map holds, while one taken for the reply is an
    /// attachment — and a resend of it keeps telling them apart.
    func testASentReplyTellsACopiedPhotoFromOneTakenForIt() throws {
        let (zinData, _, id) = try store()
        let received = ZinMessage(externalId: "task", numericTemplateId: id, token: "t", status: .newMessage)
        received.incoming = true
        received.items = [item(Self.photoId, "srv-uuid")]

        // ZinTemplateDetailView.startReply.
        let reply = ZinMessage(externalId: "reply", numericTemplateId: id, token: "t", status: .newMessage)
        reply.items = received.items
        reply.copyAttachments(forReplyTo: received)
        reply.replyToId = received.externalId
        let form = try open(reply, zinData: zinData, creation: .reply)
        try media(Int(Self.replyPhotoId), in: form).capture(image: image(.red))
        let attachments = reply.saveItems(template: form, zinData: zinData)
        XCTAssertEqual(reply.serverAttachmentIds, ["srv-uuid"])
        let queued = reply.queueForSend(attachments)
        zinData.enqueueMessage(reply, requestData: Data([1]), attachments: queued, fullSend: true)

        // Sent (ZinData.settle).
        reply.sendState = .sent
        reply.fullySent = true
        reply.keepSentAttachments()
        let sent = try open(reply, zinData: zinData)
        XCTAssertEqual(sent.androidStatus, .sent)
        guard case .string("srv-uuid") = ZinSetUp.ruleValue(at: Int(Self.photoId), temp: sent) else {
            return XCTFail("the copied photo is the server's STRING")
        }
        XCTAssertEqual(try media(Int(Self.photoId), in: sent).uploadedString, "srv-uuid", "and JS is handed it")
        guard case .other = ZinSetUp.ruleValue(at: Int(Self.replyPhotoId), temp: sent) else {
            return XCTFail("the reply's own photo is an attachment")
        }

        // ZinTemplateDetailView.startResend.
        let duplicate = ZinMessage(externalId: "dup", numericTemplateId: id, token: "t", status: .newMessage)
        duplicate.items = reply.items
        duplicate.copyAttachments(forResendOf: reply)
        duplicate.replyToId = reply.replyToId
        duplicate.resendOfId = reply.externalId
        let resend = try open(duplicate, zinData: zinData, creation: .resend)
        guard case .string("srv-uuid") = ZinSetUp.ruleValue(at: Int(Self.photoId), temp: resend) else {
            return XCTFail("a resend's copy of it too")
        }
        guard case .other = ZinSetUp.ruleValue(at: Int(Self.replyPhotoId), temp: resend) else {
            return XCTFail("a resend's own photo")
        }
    }

    /// A remote load's uuids with no attachment beside them, in a draft that
    /// never left the device: a row's is the server's STRING, the top
    /// level's a value held as it came. Saved and reopened, both are still
    /// there as they were, and still sent — no longer dropped as a uuid never
    /// uploaded. One an older build captured, with nothing behind it, still
    /// is.
    func testARemoteLoadsUuidsSurviveADraftReopen() throws {
        let (zinData, container, id) = try store()
        func wire(_ id: Int32, _ s: String) -> Ams_Protos_Data.Item {
            var i = Ams_Protos_Data.Item()
            i.id = id
            i.key = "k\(id)"
            i.value.type = .string
            i.value.stringValue = s
            return i
        }
        var row = Ams_Protos_Data()
        row.items = [wire(Self.entryPhotoId, "row-uuid")]
        var rows = Ams_Protos_Data.Item()
        rows.id = Self.entriesId
        rows.key = "Entries"
        rows.value.type = .mapArray
        rows.value.mapArrayValue = [row]
        var record = Ams_Protos_Data()
        record.items = [wire(Self.photoId, "top-uuid"), rows]
        var pb = Ams_Protos_RemoteLoadResponse()
        pb.remoteData = [record]
        let response = try XCTUnwrap(TranssendSwiftProtoIO.remoteLoadResponse(fromData: pb.serializedData()))

        let draft = ZinMessage(externalId: "d", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(draft, zinData: zinData, creation: .compose)
        form.mergeRemoteData(try XCTUnwrap(response.results.first), attachments: response.attachments, zinData: zinData)
        let entry = try XCTUnwrap(form.getAllListCards().first { $0.dataId == Int(Self.entriesId) }?.templates.first)
        XCTAssertEqual(try media(Int(Self.entryPhotoId), in: entry).uploadedString, "row-uuid")
        XCTAssertEqual(try media(Int(Self.photoId), in: form).passthroughItem?.stringValue, "top-uuid")

        draft.saveDraftItems(template: form, zinData: zinData)
        zinData.safeDraft(message: draft)
        XCTAssertEqual(draft.serverAttachmentIds, ["row-uuid"])
        XCTAssertEqual(draft.heldMediaStringIds, ["top-uuid"])

        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        let reopened = try open(reread, zinData: zinData)
        let entry2 = try XCTUnwrap(reopened.getAllListCards().first { $0.dataId == Int(Self.entriesId) }?.templates.first)
        let rowPhoto = try media(Int(Self.entryPhotoId), in: entry2)
        XCTAssertEqual(rowPhoto.uploadedAttachmentId, "row-uuid")
        XCTAssertEqual(rowPhoto.uploadedString, "row-uuid", "still the server's STRING")
        let topPhoto = try media(Int(Self.photoId), in: reopened)
        XCTAssertEqual(topPhoto.passthroughItem?.stringValue, "top-uuid", "held as it came")
        XCTAssertFalse(topPhoto.hasMediaValue)

        _ = reread.saveItems(template: reopened, zinData: zinData)
        XCTAssertEqual(reread.items.first { $0.id == Self.photoId }?.stringValue, "top-uuid")
        let sentRow = reread.items.first { $0.id == Self.entriesId }?.mapArrayValue.first
        XCTAssertEqual(sentRow?.items.first { $0.id == Self.entryPhotoId }?.stringValue, "row-uuid")

        // An older build's capture, saved with no bytes and no mark.
        let legacy = ZinMessage(externalId: "l", numericTemplateId: id, token: "t", status: .newMessage)
        legacy.items = [item(Self.photoId, "never-uploaded")]
        let legacyForm = try open(legacy, zinData: zinData)
        XCTAssertFalse(try media(Int(Self.photoId), in: legacyForm).hasMediaValue)
    }

    // MARK: - A second sub-form at the same slot (F28)

    /// Two direct links share key 0 (#257). A photo taken in the first
    /// sub-form, not yet saved, shows in the second in a draft that never
    /// left the device — Android's sub-forms share the MAP, attachment and
    /// all — and the root's attachments are left as they were.
    func testASecondSubFormShowsAPhotoTakenInTheFirst() throws {
        func linked(_ numericId: Int64, _ name: String) -> Ams_Protos_Template {
            var pb = Ams_Protos_Template()
            pb.name = name
            pb.externalID = "g2a-\(numericId)"
            pb.externalNumericID = numericId
            pb.root = false
            var card = Ams_Protos_Template.FormCard()
            card.name = name
            card.root = true
            card.externalID = 1
            card.order = 1
            card.mediaFields = [mediaField(9600, "LinkedPhoto", order: 1)]
            pb.formCards = [card]
            return pb
        }
        let (zinData, container, id) = try store()
        for pb in [linked(6301, "First"), linked(6302, "Second")] {
            container.mainContext.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                                     sourceSummaryTemplate: "", sourceTitleTemplate: "", longName: pb.name,
                                                     root: false, fullTemplate: try pb.serializedData()))
        }
        try container.mainContext.save()

        let draft = ZinMessage(externalId: "d", numericTemplateId: id, token: "t", status: .newMessage)
        let root = try open(draft, zinData: zinData, creation: .compose)
        let before = root.messageAttachments.map { Set($0.byId.keys) }
        let first = try XCTUnwrap(root.linkedForm(templateId: 6301, at: ZinTemplateLinks.directLinkKey, zinData: zinData))
        let taken = try media(9600, in: first)
        taken.capture(image: image(.red))
        let uuid = try XCTUnwrap(taken.attachmentId)

        let second = try XCTUnwrap(root.linkedForm(templateId: 6302, at: ZinTemplateLinks.directLinkKey, zinData: zinData))
        let shown = try media(9600, in: second)
        XCTAssertEqual(shown.attachmentId, uuid)
        XCTAssertNotNil(shown.capturedImage)
        XCTAssertEqual(root.messageAttachments.map { Set($0.byId.keys) }, before, "the root's are as they were")
        XCTAssertEqual(root.messageAttachments?.uuidsLeftDevice, false)
    }
}

/// `ZinMessage` as the build before this package stored it, under the same
/// version label, as existing installs have it on disk.
enum PreAttachmentFilesSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [ZinMessage.self] }

    @Model
    final class ZinMessage {
        var externalId: String
        var numericTemplateId: Int64
        var token: String
        var items: [MessageItem]
        var replyToId: String
        var wasResent: Bool
        var status: MessageSentStatus
        var messageDate: Date? = nil
        var sendState: SendState = SendState.none
        var pendingRequest: Data? = nil
        var pendingAttachments: [QueuedAttachment] = []
        var fullySent: Bool = false
        var pendingFullSend: Bool = false
        var completedDate: Date? = nil
        var openedDate: Date? = nil
        var resendOfId: String = ""
        var incoming: Bool = false
        var lastUpdated: Date? = nil
        var cancelled: Bool = false
        var retryCount: Int = 0
        var storedAttachments: [StoredAttachment] = []
        var isPartialCopy: Bool = false
        var skipAttachments: Bool = false

        init(externalId: String) {
            self.externalId = externalId
            self.numericTemplateId = 1
            self.token = ""
            self.items = []
            self.replyToId = ""
            self.wasResent = false
            self.status = .newMessage
        }
    }
}
