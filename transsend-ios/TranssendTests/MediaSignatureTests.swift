//
//  MediaSignatureTests.swift
//  TranssendTests
//
//  Photos and signatures as Android keeps them: an attachment made once, at
//  capture, held in the message's data with its bytes — so a draft reopens
//  with it and sends it under the same uuid — and a server's signature,
//  received or remote-loaded, sent back inline under the server's uuid.
//  Plus the parse and the pad: the guide image kept for every type, the
//  orientation, and an exported PNG of the strokes alone.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class MediaSignatureTests: XCTestCase {

    // MARK: - Fixtures and builders

    /// The Daily Timesheet's own signature field (captureMessage "Tap here to
    /// Sign", showSelectBtn false, backgroundImage "").
    private static let signatureId = 44
    /// A photo field added to the Daily Timesheet's root card.
    private static let photoId: Int32 = 9300
    /// A photo field added to the Timesheet Hour Entry child.
    private static let entryPhotoId: Int32 = 9301
    /// The Daily Timesheet's list card of hour entries.
    private static let entriesId: Int32 = 41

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

    private func mediaField(_ id: Int32, _ label: String, type: Ams_Protos_Template.MediaField.TypeEnum?, order: Int32) -> Ams_Protos_Template.MediaField {
        var f = Ams_Protos_Template.MediaField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order
        if let type { f.type = type }
        return f
    }

    private var containers: [ModelContainer] = []

    /// A signed-out ZinData on its own store, holding the Daily Timesheet
    /// with a photo on its root card, and its child with a photo too.
    private func store() throws -> (ZinData, ModelContainer, Int64) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let parent = try fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            pb.formCards[root].mediaFields.append(self.mediaField(Self.photoId, "Photo", type: .image, order: 50))
        }
        let child = try fixture("Timesheet Hour Entry_proto.txt") { pb in
            pb.formCards[0].mediaFields.append(self.mediaField(Self.entryPhotoId, "EntryPhoto", type: .image, order: 50))
        }
        for pb in [parent, child] {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, container, parent.externalNumericID)
    }

    /// The message opened as ZinTemplateDetailView.onAppear opens it: on a
    /// template decoded for it alone.
    private func open(_ message: ZinMessage, zinData: ZinData, creation: AMSTemplate.MessageCreation? = nil) throws -> AMSTemplate {
        let template = try XCTUnwrap(zinData.templateFor(numericId: message.numericTemplateId))
        template.creation = creation
        _ = template.load(message, zinData: zinData)
        return template
    }

    private func media(_ id: Int, in template: AMSTemplate) throws -> AMSMediaField {
        try XCTUnwrap(template.fieldWithDataId(id) as? AMSMediaField)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0, rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: rows)
    }

    private func image(_ color: UIColor, size: CGSize = CGSize(width: 8, height: 6)) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func png(_ color: UIColor) -> Data { image(color).pngData()! }

    /// The message a post would carry.
    private func posted(_ message: ZinMessage, _ attachments: [AMSAttachment]) throws -> Ams_Protos_Message {
        let data = try XCTUnwrap(TranssendSwiftProtoIO.postMessageRequest(forMessage: message, withAttachments: attachments,
                                                                          withLocation: nil, inS3Region: "us-east-1",
                                                                          inS3Bucket: "ioamsattachments"))
        return try Ams_Protos_PostMessageRequest(serializedBytes: data).message
    }

    private func value(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    /// RGBA of one pixel, in the image's pixel grid.
    private func pixel(_ image: UIImage, x: Int, y: Int) throws -> [UInt8] {
        let cg = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return bytes
    }

    // MARK: - Drafts keep their photos (#121, #172, #122)

    /// Saved as a draft, a photo, a signature and an entry's photo come back
    /// on reopen — shown, with Clear, and valid — and the send uploads the
    /// very bytes saved, under the uuids the draft's items name.
    func testDraftAttachmentsReopenAndSendUnderTheirOwnUuids() throws {
        let (zinData, container, id) = try store()
        let draft = ZinMessage(externalId: UUID().uuidString.lowercased(), numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(draft, zinData: zinData, creation: .compose)

        let photo = try media(Int(Self.photoId), in: form)
        let signature = try media(Self.signatureId, in: form)
        photo.capture(image: image(.red))
        signature.capture(image: image(.blue))
        let card = try XCTUnwrap(form.getAllListCards().first { $0.dataId == Int(Self.entriesId) })
        let entry = try XCTUnwrap(zinData.templateFor(numericId: card.childTemplateId))
        entry.prepareAsNewEntry(of: form, in: card, zinData: zinData)
        card.append(entry)
        try media(Int(Self.entryPhotoId), in: entry).capture(image: image(.green))

        let ids = [photo.attachmentId, signature.attachmentId, try media(Int(Self.entryPhotoId), in: entry).attachmentId].compactMap { $0 }
        XCTAssertEqual(Set(ids).count, 3)

        draft.saveDraftItems(template: form, zinData: zinData)
        zinData.safeDraft(message: draft)
        XCTAssertEqual(Set(draft.storedAttachmentsWithBytes.map(\.externalId)), Set(ids))
        XCTAssertEqual(value(Self.photoId, in: draft.items)?.stringValue, ids[0])

        // Read back through the store, not the object still in memory.
        let context = ModelContext(container)
        let externalId = draft.externalId
        let reread = try XCTUnwrap(context.fetch(FetchDescriptor<ZinMessage>(predicate: #Predicate { $0.externalId == externalId })).first)
        XCTAssertEqual(Set(reread.storedAttachmentsWithBytes.map(\.externalId)), Set(ids))
        let stored = Dictionary(uniqueKeysWithValues: reread.storedAttachmentsWithBytes.map { ($0.externalId, $0) })

        let reopened = try open(reread, zinData: zinData)
        let photo2 = try media(Int(Self.photoId), in: reopened)
        let signature2 = try media(Self.signatureId, in: reopened)
        XCTAssertNotNil(photo2.capturedImage)
        XCTAssertEqual(photo2.attachmentId, ids[0])
        XCTAssertNotNil(signature2.capturedImage)
        XCTAssertEqual(signature2.attachmentId, ids[1])
        XCTAssertTrue(signature2.hasValidValue(), "the required signature is there")
        let entry2 = try XCTUnwrap(reopened.getAllListCards().first { $0.dataId == Int(Self.entriesId) }?.templates.first)
        XCTAssertEqual(try media(Int(Self.entryPhotoId), in: entry2).attachmentId, ids[2])

        let attachments = reread.saveItems(template: reopened, zinData: zinData)
        XCTAssertEqual(Set(attachments.map(\.externalId)), Set(ids))
        for attachment in attachments {
            XCTAssertEqual(attachment.data, stored[attachment.externalId]?.data, "sent as saved, not re-encoded")
            XCTAssertFalse(attachment.sendsInline)
        }
        XCTAssertEqual(value(Self.photoId, in: reread.items)?.stringValue, ids[0])
        XCTAssertEqual(value(Int32(Self.signatureId), in: reread.items)?.stringValue, ids[1])
        let entryRow = value(Self.entriesId, in: reread.items)?.mapArrayValue.first
        XCTAssertEqual(entryRow?.items.first { $0.id == Self.entryPhotoId }?.stringValue, ids[2])

        let wire = try posted(reread, attachments)
        XCTAssertEqual(Set(wire.attachments.map(\.uuid)), Set(ids))
        XCTAssertTrue(wire.attachments.allSatisfy { $0.storage == .s3 && $0.data.isEmpty })

        // Queued, the send carries them from here.
        zinData.enqueueMessage(reread, requestData: Data([1]), attachments: [], fullSend: true)
        XCTAssertTrue(reread.storedAttachmentsWithBytes.isEmpty)
    }

    /// Android fixes the id at capture: saving twice names the same
    /// attachment, and only a new capture — or a Clear — changes it.
    func testAttachmentIdIsFixedAtCapture() throws {
        let (zinData, _, id) = try store()
        let message = ZinMessage(externalId: "m", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(message, zinData: zinData, creation: .compose)
        let photo = try media(Int(Self.photoId), in: form)

        photo.capture(image: image(.red))
        let first = try XCTUnwrap(photo.attachmentId)
        let token = photo.valueToken
        XCTAssertEqual(message.saveItems(template: form, zinData: zinData).first?.externalId, first)
        XCTAssertEqual(message.saveItems(template: form, zinData: zinData).first?.externalId, first)
        XCTAssertEqual(value(Self.photoId, in: message.items)?.stringValue, first)

        photo.capture(image: image(.red))
        XCTAssertNotEqual(photo.attachmentId, first)
        XCTAssertNotEqual(photo.valueToken, token)

        photo.clearMedia()
        XCTAssertNil(photo.attachmentId)
        XCTAssertFalse(photo.hasMediaValue)
        XCTAssertTrue(message.saveItems(template: form, zinData: zinData).isEmpty)
        XCTAssertNil(value(Self.photoId, in: message.items))
    }

    /// A uuid with no bytes behind it: in a draft that never left the
    /// device it was never uploaded, and is dropped; once the message came
    /// from the server, was sent, or copies one that was, it is the
    /// reference to an attachment already there, shown as a value and sent
    /// back. Anything but a uuid is held and sent back as it came.
    func testAUuidWithoutBytesIsKeptOnlyOnceItLeftTheDevice() throws {
        let (zinData, _, id) = try store()

        let draft = ZinMessage(externalId: "d", numericTemplateId: id, token: "t", status: .newMessage)
        draft.items = [item(Self.photoId, .STRING, string: "never-uploaded")]
        let draftForm = try open(draft, zinData: zinData)
        let orphan = try media(Int(Self.photoId), in: draftForm)
        XCTAssertFalse(orphan.hasMediaValue)
        XCTAssertNil(orphan.uploadedAttachmentId)
        XCTAssertTrue(draft.saveItems(template: draftForm, zinData: zinData).isEmpty)
        XCTAssertNil(value(Self.photoId, in: draft.items))

        let variants: [(String, (ZinMessage) -> Void)] = [
            ("received", { $0.incoming = true }),
            ("sent", { $0.fullySent = true; $0.sendState = .sent }),
            ("resend", { $0.resendOfId = "original" }),
            ("reply", { $0.replyToId = "original" }),
        ]
        for (name, make) in variants {
            let message = ZinMessage(externalId: name, numericTemplateId: id, token: "t", status: .newMessage)
            message.items = [item(Self.photoId, .STRING, string: "uploaded-\(name)")]
            make(message)
            let form = try open(message, zinData: zinData)
            let photo = try media(Int(Self.photoId), in: form)
            XCTAssertEqual(photo.uploadedAttachmentId, "uploaded-\(name)", name)
            XCTAssertTrue(photo.hasMediaValue, name)
            XCTAssertTrue(photo.hasValidValue(), name)
            XCTAssertTrue(message.saveItems(template: form, zinData: zinData).isEmpty, name)
            XCTAssertEqual(value(Self.photoId, in: message.items)?.stringValue, "uploaded-\(name)", name)
        }

        let held = ZinMessage(externalId: "h", numericTemplateId: id, token: "t", status: .newMessage)
        held.items = [item(Self.photoId, .INT, int: 7)]
        let heldForm = try open(held, zinData: zinData)
        XCTAssertFalse(try media(Int(Self.photoId), in: heldForm).hasMediaValue)
        _ = held.saveItems(template: heldForm, zinData: zinData)
        XCTAssertEqual(value(Self.photoId, in: held.items)?.type, .INT)
        XCTAssertEqual(value(Self.photoId, in: held.items)?.intValue, 7)
    }

    /// A received message's uuid with no bytes, and a reply's copy of it, is
    /// the plain STRING Android's data map holds, which its media view reads
    /// as no value (AMSModel.kt:16-20, AMSUIMediaField.kt:90-91): no preview
    /// or Clear — Capture and Select on the reply, nothing read-only. The
    /// uuid is still the field's, and sent, until a capture replaces it. A
    /// sent message's or a resend's is a photo taken here, and shows.
    func testAServerUuidIsNoValueToShowButIsStillSent() throws {
        let (zinData, _, id) = try store()
        let variants: [(String, Bool, (ZinMessage) -> Void)] = [
            ("received", false, { $0.incoming = true }),
            ("reply", false, { $0.replyToId = "original" }),
            ("sent", true, { $0.fullySent = true; $0.sendState = .sent }),
            ("resend", true, { $0.resendOfId = "original" }),
        ]
        for (name, shows, make) in variants {
            let message = ZinMessage(externalId: name, numericTemplateId: id, token: "t", status: .newMessage)
            message.items = [item(Self.photoId, .STRING, string: "photo-\(name)"),
                             item(Int32(Self.signatureId), .STRING, string: "sig-\(name)")]
            make(message)
            let form = try open(message, zinData: zinData)
            for field in [try media(Int(Self.photoId), in: form), try media(Self.signatureId, in: form)] {
                XCTAssertTrue(field.hasMediaValue, "\(name) \(field.label): the field holds it")
                XCTAssertEqual(field.showsMediaValue, shows, "\(name) \(field.label)")
            }
            XCTAssertTrue(message.saveItems(template: form, zinData: zinData).isEmpty, name)
            XCTAssertEqual(value(Self.photoId, in: message.items)?.stringValue, "photo-\(name)", "\(name): still sent")
            XCTAssertEqual(value(Int32(Self.signatureId), in: message.items)?.stringValue, "sig-\(name)", name)
        }

        // A reply's Capture replaces the server's uuid with a photo that shows.
        let reply = ZinMessage(externalId: "reply-capture", numericTemplateId: id, token: "t", status: .newMessage)
        reply.items = [item(Self.photoId, .STRING, string: "photo-server")]
        reply.replyToId = "original"
        let photo = try media(Int(Self.photoId), in: try open(reply, zinData: zinData))
        XCTAssertFalse(photo.showsMediaValue)
        photo.capture(image: image(.red))
        XCTAssertTrue(photo.showsMediaValue)
        XCTAssertNil(photo.uploadedAttachmentId)
        XCTAssertNotEqual(photo.attachmentId, "photo-server")
    }

    // MARK: - Received signatures (#130)

    /// A downloaded task keeps the signature bytes its top-level items name
    /// (not an entry's, not an image, not one no item names), shows them,
    /// and a reply sends them back inline under the same uuid.
    func testReceivedSignatureIsKeptShownAndRepliedInline() throws {
        let (zinData, container, id) = try store()
        let sigBytes = png(.black)

        func attachment(_ uuid: String, _ type: Ams_Protos_Attachment.TypeEnum, _ data: Data) -> Ams_Protos_Attachment {
            var a = Ams_Protos_Attachment()
            a.uuid = uuid
            a.type = type
            a.data = data
            return a
        }
        func wireString(_ id: Int32, _ s: String) -> Ams_Protos_Data.Item {
            var i = Ams_Protos_Data.Item()
            i.id = id
            i.key = "k\(id)"
            i.value.type = .string
            i.value.stringValue = s
            return i
        }
        var row = Ams_Protos_Data()
        row.items = [wireString(Self.entryPhotoId, "entry-sig")]
        var rows = Ams_Protos_Data.Item()
        rows.id = Self.entriesId
        rows.key = "Entries"
        rows.value.type = .mapArray
        rows.value.mapArrayValue = [row]

        var task = Ams_Protos_Message()
        task.externalID = "task-1"
        task.numericTemplateID = id
        task.type = .standard
        task.data.items = [wireString(Int32(Self.signatureId), "sig-uuid"), wireString(Self.photoId, "img-uuid"), rows]
        task.attachments = [
            attachment("sig-uuid", .signature, sigBytes),
            attachment("entry-sig", .signature, png(.gray)),
            attachment("img-uuid", .image, png(.red)),
            attachment("nobody", .signature, png(.gray)),
        ]
        var response = Ams_Protos_DownloadMessagesResponse()
        response.messages = [task]
        try zinData.applyDownload(response)

        let received = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first { $0.externalId == "task-1" })
        XCTAssertEqual(received.storedAttachmentsWithBytes.map(\.externalId), ["sig-uuid"])
        XCTAssertEqual(received.storedAttachmentsWithBytes.first?.inline, true)
        XCTAssertEqual(received.storedAttachmentsWithBytes.first?.data, sigBytes)

        let shown = try open(received, zinData: zinData)
        XCTAssertFalse(shown.messageEditable)
        XCTAssertEqual(try media(Self.signatureId, in: shown).attachmentId, "sig-uuid")
        XCTAssertNotNil(try media(Self.signatureId, in: shown).capturedImage)
        XCTAssertEqual(try media(Int(Self.photoId), in: shown).uploadedAttachmentId, "img-uuid")

        // ZinTemplateDetailView.startReply.
        let reply = ZinMessage(externalId: "reply", numericTemplateId: id, token: received.token, status: .newMessage)
        reply.items = received.items
        reply.copyAttachments(forReplyTo: received)
        reply.replyToId = received.externalId
        let form = try open(reply, zinData: zinData, creation: .reply)
        XCTAssertEqual(try media(Self.signatureId, in: form).attachmentId, "sig-uuid")

        let attachments = reply.saveItems(template: form, zinData: zinData)
        let signature = try XCTUnwrap(attachments.first { $0.externalId == "sig-uuid" })
        XCTAssertTrue(signature.sendsInline)
        XCTAssertEqual(signature.data, sigBytes)
        XCTAssertEqual(value(Int32(Self.signatureId), in: reply.items)?.stringValue, "sig-uuid")

        let wire = try posted(reply, attachments)
        let sent = try XCTUnwrap(wire.attachments.first { $0.uuid == "sig-uuid" })
        XCTAssertEqual(sent.storage, .local)
        XCTAssertEqual(sent.type, .signature)
        XCTAssertEqual(sent.data, sigBytes)
    }

    /// Sending hands a photo to the S3 queue but keeps the server's
    /// signature with the message, as Android's sent message keeps it in its
    /// data: shown when the sent reply is reopened, and sent inline again by
    /// a resend (CardManager.java:142-146). The photo comes back to the
    /// message once the send is confirmed, and the resend uploads it again.
    func testAServerSignatureOutlivesItsSendAndGoesBackWithAResend() throws {
        let (zinData, _, id) = try store()
        let sigBytes = png(.black)
        let received = ZinMessage(externalId: "task", numericTemplateId: id, token: "t", status: .newMessage)
        received.incoming = true
        received.items = [item(Int32(Self.signatureId), .STRING, string: "sig-uuid")]
        received.storedAttachments = [StoredAttachment(externalId: "sig-uuid", type: .signature, mimeType: "image/png",
                                                       data: sigBytes, inline: true)]

        let reply = ZinMessage(externalId: "reply", numericTemplateId: id, token: "t", status: .newMessage)
        reply.items = received.items
        reply.storedAttachments = received.storedAttachments
        reply.replyToId = received.externalId
        let form = try open(reply, zinData: zinData, creation: .reply)
        try media(Int(Self.photoId), in: form).capture(image: image(.red))
        let photoId = try XCTUnwrap(try media(Int(Self.photoId), in: form).attachmentId)

        // ZinTemplateDetailView.sendDraft.
        let attachments = reply.saveItems(template: form, zinData: zinData)
        let queued = reply.queueForSend(attachments)
        XCTAssertEqual(queued.map(\.externalId), [photoId], "only the photo goes to S3")
        zinData.enqueueMessage(reply, requestData: Data([1]), attachments: queued, fullSend: true)
        XCTAssertEqual(reply.storedAttachmentsWithBytes.map(\.externalId), ["sig-uuid"])
        XCTAssertEqual(reply.storedAttachmentsWithBytes.first?.data, sigBytes)

        // Sent (ZinData.settle): the signature stays, and — as Android's sent
        // message keeps its attachments (CardManager.java:141-146) — so does
        // the photo, shown with its bytes rather than as a bare uuid.
        reply.sendState = .sent
        reply.fullySent = true
        reply.keepSentAttachments()
        let sentView = try open(reply, zinData: zinData)
        XCTAssertFalse(sentView.messageEditable)
        XCTAssertNotNil(try media(Self.signatureId, in: sentView).capturedImage)
        XCTAssertNotNil(try media(Int(Self.photoId), in: sentView).capturedImage)
        XCTAssertEqual(try media(Int(Self.photoId), in: sentView).attachmentId, photoId)

        // ZinTemplateDetailView.startResend.
        let resend = ZinMessage(externalId: "resend", numericTemplateId: id, token: "t", status: .newMessage)
        resend.items = reply.items
        resend.copyAttachments(forResendOf: reply)
        resend.resendOfId = reply.externalId
        let resendForm = try open(resend, zinData: zinData, creation: .resend)
        let again = resend.saveItems(template: resendForm, zinData: zinData)
        let signature = try XCTUnwrap(again.first { $0.externalId == "sig-uuid" })
        XCTAssertTrue(signature.sendsInline)
        let photo = try XCTUnwrap(again.first { $0.externalId == photoId }, "the photo is uploaded again")
        XCTAssertFalse(photo.sendsInline)
        let wire = try XCTUnwrap(try posted(resend, again).attachments.first { $0.uuid == "sig-uuid" })
        XCTAssertEqual(wire.storage, .local)
        XCTAssertEqual(wire.data, sigBytes)

        // Cleared before the send, the signature is gone from the message too.
        let cleared = ZinMessage(externalId: "cleared", numericTemplateId: id, token: "t", status: .newMessage)
        cleared.items = received.items
        cleared.storedAttachments = received.storedAttachments
        cleared.replyToId = received.externalId
        let clearedForm = try open(cleared, zinData: zinData, creation: .reply)
        try media(Self.signatureId, in: clearedForm).clearMedia()
        _ = cleared.queueForSend(cleared.saveItems(template: clearedForm, zinData: zinData))
        XCTAssertTrue(cleared.storedAttachmentsWithBytes.isEmpty)
    }

    /// A server's signature goes back labelled as it came, and as Android
    /// labels every SIGNATURE (image/png, AMSMessage.java:514-516) when it
    /// came without a type — as a remote load's often does.
    func testAnInlineSignatureWithoutAMimeTypeIsSentAsPng() throws {
        let message = ZinMessage(externalId: "m", numericTemplateId: 1, token: "t", status: .newMessage)
        func inline(_ uuid: String, _ mime: String?) -> AMSAttachment {
            AMSAttachment(externalId: uuid, type: .signature, status: .received, data: png(.black),
                          url: nil, height: nil, width: nil, mimeType: mime, localIdentifier: nil)
        }
        let wire = try posted(message, [inline("none", nil), inline("blank", " "), inline("jpeg", "image/jpeg")])
        let byId = Dictionary(uniqueKeysWithValues: wire.attachments.map { ($0.uuid, $0) })
        XCTAssertEqual(byId["none"]?.mimeType, "image/png")
        XCTAssertEqual(byId["blank"]?.mimeType, "image/png")
        XCTAssertEqual(byId["jpeg"]?.mimeType, "image/jpeg")
        XCTAssertTrue(wire.attachments.allSatisfy { $0.storage == .local && $0.type == .signature })
    }

    // MARK: - Remote-load attachments (#136)

    /// A remote load's attachment keeps the server's uuid and bytes and goes
    /// back inline — through a draft too — until a new capture replaces it.
    func testRemoteLoadAttachmentIsResentInlineUnderTheServerUuid() throws {
        let (zinData, _, id) = try store()
        let bytes = png(.purple)
        var record = Ams_Protos_Data()
        var uuidItem = Ams_Protos_Data.Item()
        uuidItem.id = Int32(Self.signatureId)
        uuidItem.key = "Sign"
        uuidItem.value.type = .string
        uuidItem.value.stringValue = "remote-1"
        record.items = [uuidItem]
        var attachment = Ams_Protos_Attachment()
        attachment.uuid = "remote-1"
        attachment.data = bytes
        attachment.mimeType = "image/png"
        var pb = Ams_Protos_RemoteLoadResponse()
        pb.remoteData = [record]
        pb.remoteAttachment = [attachment]
        let response = try XCTUnwrap(TranssendSwiftProtoIO.remoteLoadResponse(fromData: pb.serializedData()))

        let message = ZinMessage(externalId: "m", numericTemplateId: id, token: "t", status: .newMessage)
        let form = try open(message, zinData: zinData, creation: .compose)
        form.mergeRemoteData(try XCTUnwrap(response.results.first), attachments: response.attachments, zinData: zinData)
        let signature = try media(Self.signatureId, in: form)
        XCTAssertEqual(signature.attachmentId, "remote-1")
        XCTAssertNotNil(signature.capturedImage)

        let attachments = message.saveItems(template: form, zinData: zinData)
        let sent = try XCTUnwrap(attachments.first)
        XCTAssertEqual(sent.externalId, "remote-1")
        XCTAssertEqual(sent.data, bytes)
        XCTAssertTrue(sent.sendsInline)
        XCTAssertEqual(try posted(message, attachments).attachments.first?.storage, .local)

        // Through a draft: still the server's, still inline.
        message.saveDraftItems(template: form, zinData: zinData)
        zinData.safeDraft(message: message)
        let reopened = try open(message, zinData: zinData)
        let again = message.saveItems(template: reopened, zinData: zinData)
        XCTAssertEqual(again.first?.externalId, "remote-1")
        XCTAssertEqual(again.first?.sendsInline, true)

        // A signature drawn here replaces it and is uploaded.
        try media(Self.signatureId, in: reopened).capture(image: image(.blue))
        let drawn = message.saveItems(template: reopened, zinData: zinData)
        XCTAssertNotEqual(drawn.first?.externalId, "remote-1")
        XCTAssertEqual(drawn.first?.sendsInline, false)
        XCTAssertEqual(try posted(message, drawn).attachments.first?.storage, .s3)
    }

    // MARK: - Video and file (#125)

    /// Android never gives either a value, so neither may send a uuid
    /// without its attachment beside it.
    func testVideoSendsAValueOnlyWithItsAttachment() throws {
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            pb.formCards[root].mediaFields.append(self.mediaField(9400, "Clip", type: .video, order: 60))
        }.serializedData()))
        let video = try media(9400, in: template)
        XCTAssertFalse(ZinMediaFieldView.showsCapture(for: video))
        XCTAssertFalse(ZinMediaFieldView.showsSelect(for: video))

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try Data([1, 2, 3]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        video.capture(videoAt: url)
        let message = ZinMessage(externalId: "m", numericTemplateId: 1, token: "t", status: .newMessage)
        let attachments = message.saveItems(template: template)
        XCTAssertEqual(value(9400, in: message.items) != nil, attachments.contains { $0.externalId == video.attachmentId },
                       "the item goes out exactly when its attachment does")
    }

    // MARK: - Capture and Select (#127, #217)

    func testCaptureAndSelectFollowAndroidsRules() {
        func field(_ type: MediaFieldType, capture: Bool, select: Bool) -> AMSMediaField {
            AMSMediaField(label: "M", fieldId: 1, dataId: 1, required: false, order: 0, validationType: .always,
                          visibilityConfig: nil, fieldSetId: nil, externalLabel: "M", showLabel: true, type: type,
                          captureMessage: nil, showCaptureButton: capture, showSelectButton: select, binaryContent: nil)
        }
        // A signature or drawing always captures, and never selects.
        for type in [MediaFieldType.signature, .drawing] {
            XCTAssertTrue(ZinMediaFieldView.showsCapture(for: field(type, capture: false, select: true)))
            XCTAssertFalse(ZinMediaFieldView.showsSelect(for: field(type, capture: true, select: true)))
        }
        // A photo by its flags, and Capture only with a camera.
        XCTAssertFalse(ZinMediaFieldView.showsCapture(for: field(.photo, capture: false, select: true)))
        XCTAssertEqual(ZinMediaFieldView.showsCapture(for: field(.photo, capture: true, select: true)), ZinCameraView.canCapture(.photo))
        XCTAssertTrue(ZinMediaFieldView.showsSelect(for: field(.photo, capture: true, select: true)))
        XCTAssertFalse(ZinMediaFieldView.showsSelect(for: field(.photo, capture: true, select: false)))
        // A file: nothing.
        XCTAssertFalse(ZinMediaFieldView.showsCapture(for: field(.file, capture: true, select: true)))
        XCTAssertFalse(ZinMediaFieldView.showsSelect(for: field(.file, capture: true, select: true)))
    }

    // MARK: - Parse (#128, #218, #129, #143, #145, #219)

    func testMediaFieldsParseAsAndroidReadsThem() throws {
        let guide = png(.orange)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            var drawing = self.mediaField(9500, "Draw", type: .drawing, order: 70)
            drawing.backgroundImage = guide
            drawing.screenOrientation = .vertical
            var photo = self.mediaField(9501, "Snap", type: .image, order: 71)
            photo.screenOrientation = .none
            photo.captureMessage = "   "
            var untyped = self.mediaField(9502, "Logo", type: nil, order: 72)
            untyped.backgroundImage = guide
            pb.formCards[root].mediaFields += [drawing, photo, untyped]
        }.serializedData()))

        // The fixture's own: a present but empty background, no orientation.
        let signature = try media(Self.signatureId, in: template)
        XCTAssertEqual(signature.captureMessage, "Tap here to Sign")
        XCTAssertEqual(signature.binaryContent, Data())
        XCTAssertNil(signature.binaryContent.flatMap { UIImage(data: $0) }, "an empty guide is no guide")
        XCTAssertEqual(signature.screenOrientation, .horizontal)
        XCTAssertFalse(signature.showSelectButton)

        let drawing = try media(9500, in: template)
        XCTAssertEqual(drawing.binaryContent, guide, "kept for a drawing, not only a display")
        XCTAssertEqual(drawing.screenOrientation, .vertical)

        let photo = try media(9501, in: template)
        XCTAssertNil(photo.captureMessage, "a blank message is none")
        XCTAssertEqual(photo.screenOrientation, .none)

        let untyped = try media(9502, in: template)
        XCTAssertEqual(untyped.type, .display)
        XCTAssertEqual(untyped.binaryContent, guide)
        XCTAssertFalse(untyped.getShowLabel())

        XCTAssertEqual(ZinSignatureView.orientations(for: .horizontal), .allButUpsideDown)
        XCTAssertEqual(ZinSignatureView.orientations(for: .vertical), .allButUpsideDown)
    }

    // MARK: - The pad's image (#128, #218)

    /// The PNG is the strokes on white at the pad's size: nothing of the
    /// guide behind them.
    func testSignatureExportsStrokesOnWhiteAtPadSize() throws {
        let drawn = try XCTUnwrap(ZinSignatureView.exportImage(drawings: [[CGPoint(x: 10, y: 20), CGPoint(x: 90, y: 20)]],
                                                              size: CGSize(width: 100, height: 40), scale: 2))
        XCTAssertEqual(drawn.size, CGSize(width: 100, height: 40))
        XCTAssertEqual(drawn.cgImage?.width, 200)
        let blank = try pixel(drawn, x: 4, y: 4)
        XCTAssertTrue(blank.allSatisfy { $0 >= 250 }, "white where nothing is drawn: \(blank)")
        let stroke = try pixel(drawn, x: 100, y: 40)
        XCTAssertTrue(stroke[0] < 100 && stroke[1] < 100 && stroke[2] < 100, "dark on the stroke: \(stroke)")
        XCTAssertNil(ZinSignatureView.exportImage(drawings: [], size: .zero, scale: 2), "no pad laid out, nothing to keep")
    }

    // MARK: - Store upgrade

    /// A store written before `storedAttachments` existed opens in place,
    /// its queued attachments intact.
    func testAStoreFromBeforeStoredAttachmentsOpensInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("old.store")

        do {
            let schema = Schema(versionedSchema: PreStoredAttachmentsSchema.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let row = PreStoredAttachmentsSchema.ZinMessage(externalId: "queued")
            row.pendingAttachments = [QueuedAttachment(externalId: "a1", mimeType: "image/jpeg", data: Data([9]), isImageOrSignature: true)]
            old.mainContext.insert(row)
            try old.mainContext.save()
        }

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, migrationPlan: ZinMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let row = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(row.externalId, "queued")
        XCTAssertTrue(row.storedAttachments.isEmpty)
        XCTAssertEqual(row.pendingAttachments.map(\.externalId), ["a1"])

        row.storedAttachments = [StoredAttachment(externalId: "s1", type: .signature, mimeType: "image/png", data: Data([1]), inline: true)]
        try container.mainContext.save()
        let reread = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(reread.storedAttachments.first?.type, .signature)
        XCTAssertEqual(reread.storedAttachments.first?.inline, true)
    }
}

/// `ZinMessage` as the build before this package stored it, under the same
/// version label, as existing installs have it on disk.
enum PreStoredAttachmentsSchema: VersionedSchema {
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
