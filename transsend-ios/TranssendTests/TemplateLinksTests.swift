//
//  TemplateLinksTests.swift
//  TranssendTests
//
//  Link commands against Android's readLinkCommand, processLinkCommand and
//  viewSiblingTemplate (AMSIO.java:1205-1273, EditMessageUtils.kt:1406-1452,
//  CardManager.java:292-327): a link Android can't follow is no command, a
//  conditional branch holds only on the card showing and only on a value
//  there, and a template link opens a sub-form whose data is one MAP inside
//  the message — seeded once, reused, sent at key 0 for a direct link as
//  Android keeps it (a conditional branch's at its dataId), read-only
//  where the message is, running the message's script, never offering Send,
//  and checked on Back only when a list card's link opened it.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class TemplateLinksTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let rootNumericId: Int64 = 6101
    private nonisolated static let linkedNumericId: Int64 = 6102
    private nonisolated static let statusId: Int32 = 9701
    private nonisolated static let answerId: Int32 = 9702
    private nonisolated static let elsewhereId: Int32 = 9703
    private nonisolated static let rootSeenId: Int32 = 9710
    /// The Inspect link's own dataId: its LINK_NAVIGATION event's.
    private nonisolated static let linkKey: Int32 = 9750
    /// Where a direct template link's sub-form data sits: Android's key 0.
    private nonisolated static let directKey = Int32(ZinTemplateLinks.directLinkKey)
    private nonisolated static let branchKey: Int32 = 9751
    private nonisolated static let rowsId: Int32 = 9760
    private nonisolated static let notesId: Int32 = 9801
    private nonisolated static let stampId: Int32 = 9802
    private nonisolated static let seenId: Int32 = 9804
    private nonisolated static let shownId: Int32 = 9805

    private var containers: [ModelContainer] = []

    private func textField(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                           required: Bool = false, defaultText: String? = nil,
                           displayOnly: Bool = false) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        f.isRequired = required
        if let defaultText { f.defaultText = defaultText }
        if displayOnly { f.displayOnly = true }
        return f
    }

    private func choice(_ id: Int32, _ label: String, _ choices: [String]) -> Ams_Protos_Template.ChoiceGroupField {
        var c = Ams_Protos_Template.ChoiceGroupField()
        c.label = label
        c.externalLabel = label
        c.externalID = id
        c.dataID = id
        c.order = id
        c.type = .multiple
        c.choices = choices
        return c
    }

    private func templateLink(_ label: String = "Inspect", to id: Int64? = linkedNumericId,
                              dataId: Int32? = linkKey) -> Ams_Protos_Template.LinkCommand {
        var link = Ams_Protos_Template.LinkCommand()
        link.label = label
        link.type = .template
        if let id { link.numericTemplateID = id }
        if let dataId { link.dataID = dataId }
        return link
    }

    private func branch(on dataId: Int32? = statusId, _ op: Ams_Protos_Template.LinkCommandConditional.Condition.Operation? = .equal,
                        _ value: String? = "Go", card: Int32? = nil, template: Int64? = nil,
                        targetDataId: Int32? = nil, condition: Bool = true) -> Ams_Protos_Template.LinkCommandConditional {
        var b = Ams_Protos_Template.LinkCommandConditional()
        if let card {
            b.type = .card
            b.cardID = card
        }
        if let template {
            b.type = .template
            b.numericTemplateID = template
        }
        if let targetDataId { b.dataID = targetDataId }
        if condition {
            var c = Ams_Protos_Template.LinkCommandConditional.Condition()
            if let dataId { c.dataID = dataId }
            if let op { c.operation = op }
            if let value { c.value = value }
            b.condition = c
        }
        return b
    }

    private func onValueChange(_ fn: String, of id: Int32) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = [id]
        a.event = e
        return a
    }

    /// "Job": a root card holding Status, the multiple-choice Answer and
    /// the Inspect link to "Inspection" at 9750; a second card holding
    /// Elsewhere; a list card, Rows, carrying the same link and allowing
    /// Ignore; and the metadata Seen.
    private func rootProto(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = "Job"
        pb.externalID = "tl-root"
        pb.externalNumericID = Self.rootNumericId
        pb.root = true
        var main = Ams_Protos_Template.FormCard()
        main.name = "Main"
        main.root = true
        main.externalID = 1
        main.order = 1
        main.showSendCommand = true
        main.textFields = [textField(Self.statusId, "Status")]
        main.choiceGroupFields = [choice(Self.answerId, "Answer", ["A", "B", "C"])]
        main.linkCommands = [templateLink()]
        var other = Ams_Protos_Template.FormCard()
        other.name = "Other"
        other.root = false
        other.externalID = 2
        other.order = 2
        other.choiceGroupFields = [choice(Self.elsewhereId, "Elsewhere", ["A", "B", "C"])]
        pb.formCards = [main, other]
        var rows = Ams_Protos_Template.ListCard()
        rows.name = "Rows"
        rows.root = false
        rows.externalLabel = "Rows"
        rows.externalID = 3
        rows.order = 3
        rows.dataID = Self.rowsId
        rows.childTemplateNumericID = 6199
        rows.childTemplateID = "tl-missing-child"
        rows.allowValidationIgnore = true
        rows.linkCommands = [templateLink()]
        pb.listCards = [rows]
        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.rootSeenId
        meta.key = "Seen"
        pb.metaData = [meta]
        edit(&pb)
        return pb
    }

    /// "Inspection": a root card holding Notes (required), Stamp (a STRING
    /// field with default text) and Shown (display-only, with default
    /// text), the metadata Seen, and default data for it.
    private func linkedProto(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = "Inspection"
        pb.externalID = "tl-linked"
        pb.externalNumericID = Self.linkedNumericId
        pb.root = false
        var card = Ams_Protos_Template.FormCard()
        card.name = "Inspection"
        card.root = true
        card.externalID = 1
        card.order = 1
        card.textFields = [textField(Self.notesId, "Notes", required: true),
                           textField(Self.stampId, "Stamp", type: .string, defaultText: "D"),
                           textField(Self.shownId, "Shown", type: .string, defaultText: "X", displayOnly: true)]
        pb.formCards = [card]
        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.seenId
        meta.key = "Seen"
        pb.metaData = [meta]
        var data = Ams_Protos_Data()
        var item = Ams_Protos_Data.Item()
        item.id = Self.seenId
        item.key = "Seen"
        item.value.type = .string
        item.value.stringValue = "dflt"
        data.items = [item]
        pb.messageDefaultData = data
        edit(&pb)
        return pb
    }

    /// A signed-out ZinData on its own store holding "Job" and, unless told
    /// otherwise, "Inspection".
    private func store(root rootEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       linked linkedEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withLinked: Bool = true, extra: [Ams_Protos_Template] = []) throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [rootProto(rootEdit)]
        if withLinked { pbs.append(linkedProto(linkedEdit)) }
        pbs += extra
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, context)
    }

    /// A message as its form opens it, on a template decoded for it alone.
    private func open(_ message: ZinMessage, zinData: ZinData) throws -> AMSTemplate {
        let root = try XCTUnwrap(zinData.templateFor(numericId: message.numericTemplateId))
        if message.modelContext == nil { root.creation = .compose }
        _ = root.load(message, zinData: zinData)
        root.owningMessage = message
        return root
    }

    private func newMessage() -> ZinMessage {
        ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "tok-1", status: .newMessage)
    }

    private func item(_ id: Int32, _ string: String, key: String = "") -> MessageItem {
        MessageItem(id: id, key: key.isEmpty ? "k\(id)" : key, type: .STRING, stringValue: string, stringArrayValue: [],
                    intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func map(_ id: Int32, key: String = "", _ items: [MessageItem]) -> MessageItem {
        MessageItem(id: id, key: key, type: .MAP, stringValue: "", stringArrayValue: [], intValue: 0, intArrayValue: [],
                    floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [MapArray(items: items)])
    }

    private func text(_ template: AMSTemplate, _ id: Int32) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    private func subForm(of root: AMSTemplate, zinData: ZinData, at key: Int32 = directKey) throws -> AMSTemplate {
        try XCTUnwrap(root.linkedForm(templateId: Self.linkedNumericId, at: Int(key), zinData: zinData))
    }

    /// The MAP a save put at `key`, as its items.
    private func mapItems(_ key: Int32, in items: [MessageItem]) throws -> [MessageItem] {
        let held = try XCTUnwrap(items.last { $0.id == key })
        XCTAssertEqual(held.type, .MAP)
        return try XCTUnwrap(held.mapArrayValue.first).items
    }

    private func decoded(_ pb: Ams_Protos_Template) throws -> AMSTemplate {
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: nil)
        return template
    }

    private func links(on card: AMSCard?) -> [AMSLinkCommand] {
        card?.commands.compactMap { $0 as? AMSLinkCommand } ?? []
    }

    // MARK: - Parse guards (#56, #230)

    /// AMSIO.java:1205-1250: a CARD link needs a cardId, a TEMPLATE link a
    /// numericTemplateId and a dataId, a CONDITIONAL link branches; anything
    /// else is no command at all. One whose branches all drop is still one.
    func testLinksAndroidCannotFollowAreNoCommands() throws {
        var cardNoId = Ams_Protos_Template.LinkCommand()
        cardNoId.label = "Card no id"
        cardNoId.type = .card
        var card = Ams_Protos_Template.LinkCommand()
        card.label = "Card"
        card.type = .card
        card.cardID = 2
        var empty = Ams_Protos_Template.LinkCommand()
        empty.label = "No branches"
        empty.type = .conditonal
        var dead = Ams_Protos_Template.LinkCommand()
        dead.label = "Dead branches"
        dead.type = .conditonal
        dead.conditionals = [branch(card: 2, condition: false)]

        let template = try decoded(rootProto { pb in
            pb.formCards[0].linkCommands = [cardNoId, card, self.templateLink("Template no dataId", dataId: nil),
                                            self.templateLink("Template no id", to: nil), self.templateLink("Template"),
                                            empty, dead]
        })
        let parsed = links(on: template.rootCard())
        XCTAssertEqual(Set(parsed.map(\.label)), ["Card", "Template", "Dead branches"])
        let kept = try XCTUnwrap(parsed.first { $0.label == "Dead branches" })
        XCTAssertEqual(kept.conditionals?.count, 0)
        XCTAssertEqual(ZinTemplateLinks.target(of: kept, form: template, currentCard: template.rootCard()), .none)
        XCTAssertEqual(parsed.first { $0.label == "Card" }?.dataId, 0,
                       "no dataId reads as 0, so LINK_NAVIGATION still fires (EditMessageUtils.kt:1441)")
        XCTAssertEqual(parsed.first { $0.label == "Template" }?.dataId, Int(Self.linkKey))
    }

    /// AMSIO.java:1252-1273: a branch needs a condition, and a cardId
    /// (CARD) or a numericTemplateId and a dataId (TEMPLATE). The
    /// condition's dataId, operation and value are required by the proto, so
    /// a template lacking one never decodes at all, here or on Android.
    func testBranchesNeedAConditionAndATarget() throws {
        var link = Ams_Protos_Template.LinkCommand()
        link.label = "Branches"
        link.type = .conditonal
        link.conditionals = [
            branch(card: 2, condition: false),                           // no condition
            branch(),                                                    // a CARD branch with no cardId
            branch(template: Self.linkedNumericId),                      // a TEMPLATE branch with no dataId
            branch(.notEqual, "Stop", card: 2),
            branch(template: Self.linkedNumericId, targetDataId: Self.branchKey),
        ]
        let template = try decoded(rootProto { pb in pb.formCards[0].linkCommands = [link] })
        let conds = try XCTUnwrap(links(on: template.rootCard()).first?.conditionals)
        XCTAssertEqual(conds.count, 2)
        XCTAssertEqual(conds[0].type, .card)
        XCTAssertEqual(conds[0].operation, .not_equal)
        XCTAssertEqual(conds[0].targetCardId, 2)
        XCTAssertEqual(conds[1].type, .template)
        XCTAssertEqual(conds[1].targetTemplateId, Int(Self.linkedNumericId))
        XCTAssertEqual(conds[1].targetDataId, Int(Self.branchKey))
    }

    // MARK: - Conditions (#42, #114)

    /// AMSLinkCommandConditional.java:46-96: an INT_LIST is compared only
    /// through a choice group on the card showing, by the label of its
    /// first selection the template's choices have.
    func testAChoiceBranchReadsTheFirstSelectionOnTheCardShowing() throws {
        let template = try decoded(rootProto())
        let answer = try XCTUnwrap(template.fieldWithDataId(Int(Self.answerId)) as? AMSChoiceGroupField)
        let main = template.cardWithId(1)
        let other = template.cardWithId(2)
        func met(_ op: LinkCommandConditionalOperation, _ value: String, on card: AMSCard?) -> Bool {
            ZinSetUp.linkConditionMet(AMSLinkCommandConditional(type: .card, operation: op, targetCardId: 2, targetTemplateId: nil,
                                                                targetDataId: nil, dataId: Int(Self.answerId), value: value),
                                      temp: template, currentCard: card)
        }
        XCTAssertFalse(met(.equal, "A", on: main))
        XCTAssertFalse(met(.not_equal, "A", on: main), "nothing in the data: neither")

        answer.select([1, 2], choiceCount: 3)
        XCTAssertTrue(met(.equal, "B", on: main))
        XCTAssertFalse(met(.equal, "C", on: main), "only the first selection is compared")
        XCTAssertTrue(met(.not_equal, "C", on: main))
        XCTAssertFalse(met(.equal, "B", on: other), "the group isn't on the card showing")
        XCTAssertFalse(met(.not_equal, "C", on: other))
        XCTAssertFalse(met(.equal, "B", on: nil), "no card showing")

        answer.select([], choiceCount: 3)
        XCTAssertFalse(met(.equal, "A", on: main))
        XCTAssertFalse(met(.not_equal, "A", on: main), "an empty selection: neither")
    }

    /// A value missing from the data map is neither equal nor not equal; a
    /// STRING there, blank or not, is compared as it is held.
    func testMissingValuesMatchNeitherWay() throws {
        let template = try decoded(rootProto())
        let main = template.rootCard()
        func met(_ dataId: Int32, _ op: LinkCommandConditionalOperation, _ value: String, on card: AMSCard?) -> Bool {
            ZinSetUp.linkConditionMet(AMSLinkCommandConditional(type: .card, operation: op, targetCardId: 2, targetTemplateId: nil,
                                                                targetDataId: nil, dataId: Int(dataId), value: value),
                                      temp: template, currentCard: card)
        }
        XCTAssertFalse(met(Self.statusId, .not_equal, "Go", on: main), "an empty text field holds nothing")
        XCTAssertFalse(met(Self.rootSeenId, .not_equal, "Go", on: main), "nor does metadata never set")
        XCTAssertFalse(met(9999, .not_equal, "Go", on: main), "nor an id nothing holds")

        try text(template, Self.statusId).stringValue = "Open"
        XCTAssertTrue(met(Self.statusId, .equal, "Open", on: main))
        XCTAssertTrue(met(Self.statusId, .not_equal, "Go", on: main))
        XCTAssertFalse(met(Self.statusId, .equal, "Open", on: nil))

        try XCTUnwrap(template.metaWithId(Int(Self.rootSeenId))).stringValue = ""
        XCTAssertTrue(met(Self.rootSeenId, .equal, "", on: main), "a STRING the map holds is compared, blank too")
        XCTAssertTrue(met(Self.rootSeenId, .not_equal, "Go", on: main))
    }

    // MARK: - Where a link goes (#37, #257)

    /// The direct link's data sits at key 0, as Android keeps it — not at
    /// its own dataId, which only names its LINK_NAVIGATION — and a
    /// conditional template branch's at the branch's dataId.
    func testADirectTemplateLinksDataIsAtKeyZeroAsAndroidKeepsIt() throws {
        var link = Ams_Protos_Template.LinkCommand()
        link.label = "Branches"
        link.type = .conditonal
        link.dataID = 9770
        link.conditionals = [branch(.equal, "Card", card: 2),
                             branch(.equal, "Go", template: Self.linkedNumericId, targetDataId: Self.branchKey)]
        let template = try decoded(rootProto { pb in pb.formCards[0].linkCommands.append(link) })
        let main = template.rootCard()
        let direct = try XCTUnwrap(links(on: main).first { $0.type == .template })
        let conditional = try XCTUnwrap(links(on: main).first { $0.type == .conditional })

        XCTAssertEqual(Self.directKey, 0)
        XCTAssertEqual(direct.dataId, Int(Self.linkKey), "the link's own dataId stays its LINK_NAVIGATION's")
        XCTAssertEqual(ZinTemplateLinks.target(of: direct, form: template, currentCard: main),
                       .template(id: Self.linkedNumericId, key: Int(Self.directKey)))
        XCTAssertEqual(ZinTemplateLinks.target(of: conditional, form: template, currentCard: main), .none)
        try text(template, Self.statusId).stringValue = "Go"
        XCTAssertEqual(ZinTemplateLinks.target(of: conditional, form: template, currentCard: main),
                       .template(id: Self.linkedNumericId, key: Int(Self.branchKey)))
        try text(template, Self.statusId).stringValue = "Card"
        XCTAssertEqual(ZinTemplateLinks.target(of: conditional, form: template, currentCard: main), .card(2))
    }

    /// The sub-form a link on the root card opens, at the key the link
    /// keeps its data at, as the form's followLink opens it.
    private func follow(_ label: String, on root: AMSTemplate, zinData: ZinData) throws -> AMSTemplate {
        let main = root.rootCard()
        let link = try XCTUnwrap(links(on: main).first { $0.label == label })
        var opened: (id: Int64, key: Int)?
        if case .template(let id, let key) = ZinTemplateLinks.target(of: link, form: root, currentCard: main) {
            opened = (id, key)
        }
        let target = try XCTUnwrap(opened, "a template link")
        return try XCTUnwrap(root.linkedForm(templateId: target.id, at: target.key, zinData: zinData))
    }

    /// A message from an Android device carries a direct link's sub-form at
    /// key 0, and following the link opens it there; nothing at the link's
    /// own dataId is read for it.
    func testAMessageFromAnAndroidDeviceOpensItsSubFormAtKeyZero() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.incoming = true
        message.items = [map(0, key: "Inspection", [item(Self.notesId, "From an Android device")]),
                         map(Self.linkKey, key: "Stray", [item(Self.notesId, "not the link's slot")])]
        context.insert(message)
        let root = try open(message, zinData: zinData)

        let sibling = try follow("Inspect", on: root, zinData: zinData)
        XCTAssertEqual(try text(sibling, Self.notesId).storedValue, "From an Android device")
        XCTAssertTrue(root.linkedForms[0] === sibling)
        XCTAssertNil(root.linkedForms[Int(Self.linkKey)])
    }

    /// Every direct link in one form shares the MAP at key 0, whatever
    /// template it opens: a second link to another template shows the data
    /// already there, and the save sends one MAP, holding the form last
    /// opened on it (CardManager.java:299-313).
    func testASecondDirectLinkReusesKeyZeroWhateverItOpens() throws {
        let otherId: Int64 = 6103
        var survey = linkedProto { pb in
            pb.name = "Survey"
            pb.externalID = "tl-survey"
            pb.externalNumericID = otherId
            pb.formCards[0].name = "Survey"
        }
        survey.messageDefaultData = Ams_Protos_Data()
        let (zinData, _) = try store(root: { pb in
            var second = Ams_Protos_Template.LinkCommand()
            second.label = "Survey"
            second.type = .template
            second.numericTemplateID = otherId
            second.dataID = 9771
            pb.formCards[0].linkCommands.append(second)
        }, extra: [survey])
        let message = newMessage()
        let root = try open(message, zinData: zinData)

        let inspection = try follow("Inspect", on: root, zinData: zinData)
        try text(inspection, Self.notesId).stringValue = "Shared"
        let other = try follow("Survey", on: root, zinData: zinData)
        XCTAssertFalse(other === inspection)
        XCTAssertEqual(other.templateId, otherId)
        XCTAssertEqual(try text(other, Self.notesId).storedValue, "Shared", "the slot's data, shown by the template the link names")
        XCTAssertTrue(root.linkedForms[0] === other)

        try text(other, Self.notesId).stringValue = "Surveyed"
        _ = message.saveItems(template: root, zinData: zinData)
        XCTAssertEqual(message.items.filter { $0.type == .MAP }.map(\.id), [0], "one MAP, at key 0")
        XCTAssertEqual(try mapItems(0, in: message.items).first { $0.id == Self.notesId }?.stringValue, "Surveyed")
        XCTAssertNil(message.items.first { $0.id == 9771 })
    }

    // MARK: - The sub-form's data (#37, #256)

    /// Opened from a new message, the sub-form is decoded for it, parented
    /// by it and seeded with the linked template's default text and default
    /// data; the save nests its data as a MAP at key 0, and the
    /// message reopened fills a fresh sub-form from that MAP alone.
    func testASubFormOfANewMessageIsSeededSavedAsAMapAndRestored() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try open(message, zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)

        XCTAssertTrue(sibling.parentTemplate === root)
        XCTAssertTrue(sibling.isSibling)
        XCTAssertTrue(sibling.messageRoot === root)
        XCTAssertTrue(root.linkedForms[Int(Self.directKey)] === sibling)
        XCTAssertEqual(try text(sibling, Self.stampId).storedValue, "D", "a STRING field's default text")
        XCTAssertNil(try text(sibling, Self.shownId).storedValue, "a display-only one only shows it")
        XCTAssertEqual(sibling.metaWithId(Int(Self.seenId))?.stringValue, "dflt")
        XCTAssertTrue(try subForm(of: root, zinData: zinData) === sibling, "made once, then reused")

        try text(sibling, Self.notesId).stringValue = "Leaking"
        try text(sibling, Self.stampId).clearStoredValue()
        _ = message.saveItems(template: root, zinData: zinData)
        let saved = try mapItems(Self.directKey, in: message.items)
        XCTAssertEqual(saved.first { $0.id == Self.notesId }?.stringValue, "Leaking")
        XCTAssertNil(saved.first { $0.id == Self.stampId })
        XCTAssertEqual(saved.first { $0.id == Self.seenId }?.stringValue, "dflt")
        XCTAssertNil(message.items.first { $0.id == Self.notesId }, "the message holds the MAP, not the sub-form's fields")
        XCTAssertNil(message.items.first { $0.id == Self.linkKey }, "at Android's shared key 0, not the link's dataId")

        let reopened = try open(message, zinData: zinData)
        XCTAssertTrue(reopened.linkedForms.isEmpty, "nothing opened on the new instance yet")
        let again = try subForm(of: reopened, zinData: zinData)
        XCTAssertFalse(again === sibling, "each open of the message decodes its own")
        XCTAssertEqual(try text(again, Self.notesId).storedValue, "Leaking")
        XCTAssertNil(try text(again, Self.stampId).storedValue, "a stored MAP gets no defaults")
    }

    /// A MAP no link opened goes back as the message carried it, and one a
    /// link opened goes back under the key it came with.
    func testAStoredSubFormGoesBackAsItCame() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.items = [map(Self.directKey, key: "Inspection", [item(Self.notesId, "kept")]),
                         map(Self.branchKey, key: "Other", [item(Self.notesId, "untouched")])]
        context.insert(message)
        let root = try open(message, zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)
        XCTAssertEqual(try text(sibling, Self.notesId).storedValue, "kept")

        _ = message.saveItems(template: root, zinData: zinData)
        XCTAssertEqual(message.items.filter { $0.id == Self.directKey }.count, 1, "one item at the id")
        XCTAssertEqual(message.items.first { $0.id == Self.directKey }?.key, "Inspection")
        XCTAssertEqual(try mapItems(Self.directKey, in: message.items).first { $0.id == Self.notesId }?.stringValue, "kept")
        XCTAssertEqual(try mapItems(Self.branchKey, in: message.items).first { $0.id == Self.notesId }?.stringValue, "untouched")
    }

    /// Opening a stored sub-form and changing nothing is no change: its MAP
    /// goes back where the message held it, as Android's MAP stays put in
    /// the data, so the form's baseline still matches and Back doesn't ask.
    func testOpeningAStoredSubFormLeavesTheMessagesItemsAsTheyWere() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        let first = try open(message, zinData: zinData)
        try text(try subForm(of: first, zinData: zinData), Self.notesId).stringValue = "one"
        try text(try subForm(of: first, zinData: zinData, at: Self.branchKey), Self.notesId).stringValue = "two"
        _ = message.saveItems(template: first, zinData: zinData)
        context.insert(message)
        XCTAssertEqual(message.items.filter { $0.type == .MAP }.map(\.id), [Self.directKey, Self.branchKey])

        let reopened = try open(message, zinData: zinData)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(ZinMessage.record(of: reopened, zinData: zinData))
        // The later of the two, which went last among the items it came with.
        XCTAssertEqual(try text(try subForm(of: reopened, zinData: zinData, at: Self.branchKey), Self.notesId).storedValue, "two")
        let after = try encoder.encode(ZinMessage.record(of: reopened, zinData: zinData))
        XCTAssertEqual(String(decoding: after, as: UTF8.self), String(decoding: before, as: UTF8.self))
        _ = message.saveItems(template: reopened, zinData: zinData)
        XCTAssertEqual(message.items.filter { $0.type == .MAP }.map(\.id), [Self.directKey, Self.branchKey])
    }

    /// The template isn't on the device: nothing opens and nothing is put
    /// in the data. One with no root card is still kept at the id, as
    /// Android puts the MAP before it looks for the card.
    func testALinkThatCannotShowOpensNothing() throws {
        let (missing, _) = try store(withLinked: false)
        let message = newMessage()
        let root = try open(message, zinData: missing)
        XCTAssertNil(root.linkedForm(templateId: Self.linkedNumericId, at: Int(Self.directKey), zinData: missing))
        XCTAssertTrue(root.linkedForms.isEmpty)
        _ = message.saveItems(template: root, zinData: missing)
        XCTAssertNil(message.items.first { $0.id == Self.directKey })

        let (noRoot, _) = try store(linked: { pb in pb.formCards[0].root = false })
        let other = newMessage()
        let form = try open(other, zinData: noRoot)
        XCTAssertNil(form.linkedForm(templateId: Self.linkedNumericId, at: Int(Self.directKey), zinData: noRoot))
        XCTAssertNotNil(form.linkedForms[Int(Self.directKey)])
        _ = other.saveItems(template: form, zinData: noRoot)
        XCTAssertEqual(try mapItems(Self.directKey, in: other.items).first { $0.id == Self.stampId }?.stringValue, "D")
    }

    /// A slot the form's own field holds, or a value there that isn't a
    /// MAP, is no sub-form: Android's cast of it fails.
    func testASlotThatIsNoMapOpensNothing() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.items = [item(Self.directKey, "not a map")]
        context.insert(message)
        let root = try open(message, zinData: zinData)
        XCTAssertNil(root.linkedForm(templateId: Self.linkedNumericId, at: Int(Self.statusId), zinData: zinData))
        XCTAssertNil(root.linkedForm(templateId: Self.linkedNumericId, at: Int(Self.directKey), zinData: zinData))
        _ = message.saveItems(template: root, zinData: zinData)
        XCTAssertEqual(message.items.first { $0.id == Self.directKey }?.stringValue, "not a map")
    }

    /// The sub-form goes with the message it is part of, at key 0, as an
    /// Android device posts it.
    func testTheSubFormIsPostedInsideTheMessageAtKeyZero() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try open(message, zinData: zinData)
        try text(try subForm(of: root, zinData: zinData), Self.notesId).stringValue = "Posted"

        XCTAssertEqual(ZinMessageSend.sendFull(root: root, message: message, location: nil, zinData: zinData), .sent)
        let posted = try Ams_Protos_PostMessageRequest(serializedBytes: XCTUnwrap(message.pendingRequest)).message
        let sent = try XCTUnwrap(posted.data.items.first { $0.id == Self.directKey })
        XCTAssertEqual(sent.value.type, .map)
        XCTAssertEqual(sent.value.mapValue.items.first { $0.id == Self.notesId }?.value.stringValue, "Posted")
        XCTAssertNil(posted.data.items.first { $0.id == Self.notesId })
    }

    // MARK: - Status and editability (#262)

    /// A received message's sub-form opens, read-only, its rules seeing the
    /// message's status.
    func testAReceivedMessagesSubFormOpensReadOnly() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.incoming = true
        message.items = [map(Self.directKey, [item(Self.notesId, "From the office")])]
        context.insert(message)
        let root = try open(message, zinData: zinData)
        XCTAssertFalse(root.messageEditable)

        let sibling = try subForm(of: root, zinData: zinData)
        XCTAssertFalse(sibling.messageEditable)
        XCTAssertEqual(sibling.androidStatus, .in)
        let notes = try text(sibling, Self.notesId)
        XCTAssertEqual(notes.storedValue, "From the office")
        XCTAssertFalse(notes.isEditable(in: sibling))
    }

    /// The message's status follows into a sub-form already open, as the
    /// one form stack has one message.
    func testASubFormFollowsItsMessagesStatus() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try open(message, zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)
        XCTAssertTrue(sibling.messageEditable)
        message.sendState = .queued
        root.adoptStatus(of: message)
        XCTAssertFalse(sibling.messageEditable)
        XCTAssertEqual(sibling.androidStatus, .outbox)
    }

    // MARK: - Toolbar (#258)

    /// No Send or Save Draft in a sub-form; Reply, Resend and Retry only
    /// when the linked template is itself a root template.
    func testASubFormOffersNoSendAndRecoversOnlyForARootTemplate() throws {
        let (zinData, _) = try store()
        let draft = newMessage()
        let root = try open(draft, zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)
        let rootActions = ZinMessageSend.MessageActions(form: root, message: draft, card: root.rootCard())
        XCTAssertTrue(rootActions.send)
        let offered = ZinMessageSend.MessageActions(form: sibling, message: draft, card: sibling.rootCard())
        XCTAssertFalse(offered.send)
        XCTAssertFalse(offered.saveDraft)

        let (rooted, context) = try store(root: { pb in pb.settings.replyAllowed = true },
                                          linked: { pb in
                                              pb.root = true
                                              pb.settings.replyAllowed = true
                                          })
        let received = newMessage()
        received.incoming = true
        context.insert(received)
        let form = try open(received, zinData: rooted)
        let linked = try subForm(of: form, zinData: rooted)
        let recovered = ZinMessageSend.MessageActions(form: linked, message: received, card: linked.rootCard())
        XCTAssertTrue(recovered.reply, "the linked template's own root flag and settings, the message's status")
        XCTAssertFalse(recovered.send)
        XCTAssertFalse(recovered.saveDraft)

        let (unrooted, context2) = try store(root: { pb in pb.settings.replyAllowed = true },
                                             linked: { pb in pb.settings.replyAllowed = true })
        let other = newMessage()
        other.incoming = true
        context2.insert(other)
        let otherRoot = try open(other, zinData: unrooted)
        let notRoot = try subForm(of: otherRoot, zinData: unrooted)
        XCTAssertFalse(ZinMessageSend.MessageActions(form: notRoot, message: other, card: notRoot.rootCard()).reply)
    }

    // MARK: - JS (#260)

    /// A sub-form runs in the message root's script alone, on its own data;
    /// the linked template's functions never run, and with no root script
    /// nothing does.
    func testASubFormRunsTheMessagesScriptOnItsOwnData() throws {
        let (zinData, _) = try store(root: { pb in
            pb.jsFunctions = "function rootFn(m) { return { data: { Notes: 'root saw ' + m.Stamp } }; }"
        }, linked: { pb in
            pb.jsFunctions = "function ownFn(m) { return { data: { Notes: 'own' } }; }"
            pb.action = [self.onValueChange("rootFn", of: Self.stampId), self.onValueChange("ownFn", of: Self.shownId)]
        })
        let root = try open(newMessage(), zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)
        XCTAssertFalse(sibling.combinedJS(zinData: zinData).contains("ownFn"))

        sibling.onJSuserEdit(dataId: Int(Self.stampId), zinData: zinData)
        XCTAssertEqual(try text(sibling, Self.notesId).storedValue, "root saw D")
        XCTAssertNil(try text(root, Self.statusId).storedValue)
        try text(sibling, Self.notesId).clearStoredValue()
        sibling.onJSuserEdit(dataId: Int(Self.shownId), zinData: zinData)
        XCTAssertNil(try text(sibling, Self.notesId).storedValue, "the linked template's own function isn't in scope")

        let (blank, _) = try store(linked: { pb in
            pb.jsFunctions = "function ownFn(m) { return { data: { Notes: 'own' } }; }"
            pb.action = [self.onValueChange("ownFn", of: Self.stampId)]
        })
        // The root stays, as its route holds it: the sub-form's parent is weak.
        let quietRoot = try open(newMessage(), zinData: blank)
        let quiet = try subForm(of: quietRoot, zinData: blank)
        quiet.onJSuserEdit(dataId: Int(Self.stampId), zinData: blank)
        XCTAssertNil(try text(quiet, Self.notesId).storedValue, "no root script: no action runs")
    }

    // MARK: - Back (#259)

    /// Only a sub-form a list card's link opened, still on the card it
    /// opened on, is checked on Back: its own performDone, performValidation
    /// and standard check, on an editable message.
    func testLeavingASubFormAListCardOpenedChecksIt() throws {
        let (zinData, context) = try store(linked: { pb in
            pb.jsDoneFunction = "function performDone(m) { return { data: { Stamp: 'done' } }; }"
            pb.jsValidationFunction = "function performValidation(m) { return m.Notes == 'bad' ? { valid: false, errorMessage: 'No bad notes' } : { valid: true }; }"
        })
        let root = try open(newMessage(), zinData: zinData)
        let rows = try XCTUnwrap(root.cardWithId(3) as? AMSListCard)
        let sibling = try subForm(of: root, zinData: zinData)
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1]), "opened from a form card: a plain pop")
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(root, cards: [1]))

        sibling.linkSourceListCard = rows
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: []) === rows, "before the screen seeds its cards")
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1]) === rows)
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 1]) === rows,
                      "a link to the card showing pushes it again, and indexOf finds its first place")

        let report = try XCTUnwrap(ZinTemplateLinks.leavingReport(sibling, zinData: zinData))
        XCTAssertTrue(report.contains("Please enter a value for Notes."), report)
        XCTAssertEqual(try text(sibling, Self.stampId).storedValue, "done", "the linked template's performDone ran on it")
        try text(sibling, Self.notesId).stringValue = "bad"
        XCTAssertEqual(ZinTemplateLinks.leavingReport(sibling, zinData: zinData), "No bad notes")
        try text(sibling, Self.notesId).stringValue = "fine"
        XCTAssertNil(ZinTemplateLinks.leavingReport(sibling, zinData: zinData))

        let received = newMessage()
        received.incoming = true
        context.insert(received)
        let receivedRoot = try open(received, zinData: zinData)
        let readOnly = try subForm(of: receivedRoot, zinData: zinData)
        XCTAssertNil(ZinTemplateLinks.leavingReport(readOnly, zinData: zinData), "a read-only message just leaves")
    }

    /// CardManager.previousListCard (:338-352) reads the card below the
    /// current one's first place on the card stack: back on the sub-form's
    /// root card the list card its link sat on is below it again, and on
    /// any other card it is the sub-form's card pushed before — one of its
    /// own list cards included.
    func testTheCardBelowTheCurrentOneDecidesTheBackCheck() throws {
        let (zinData, _) = try store(linked: { pb in
            var parts = Ams_Protos_Template.ListCard()
            parts.name = "Parts"
            parts.root = false
            parts.externalLabel = "Parts"
            parts.externalID = 5
            parts.order = 5
            parts.dataID = 9820
            parts.childTemplateNumericID = 6198
            parts.childTemplateID = "tl-missing-part"
            pb.listCards = [parts]
            var more = Ams_Protos_Template.FormCard()
            more.name = "More"
            more.root = false
            more.externalID = 6
            more.order = 6
            pb.formCards.append(more)
        })
        let root = try open(newMessage(), zinData: zinData)
        let rows = try XCTUnwrap(root.cardWithId(3) as? AMSListCard)
        let sibling = try subForm(of: root, zinData: zinData)
        let parts = try XCTUnwrap(sibling.cardWithId(5) as? AMSListCard)
        sibling.linkSourceListCard = rows

        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 6]), "a form card below: a plain pop")
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 6, 1]) === rows, "back on the card it opened on")
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 5, 6]) === parts, "its own list card below")
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 5, 6, 5]))

        sibling.linkSourceListCard = nil
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1]))
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(sibling, cards: [1, 5, 6]) === parts,
                      "opened from a form card, still checked above its own list card")
    }

    // MARK: - Commands (#261)

    /// A set-value command in a sub-form writes into it and saves and sends
    /// the whole message, its MAP included.
    func testASubFormsSetValueSavesAndSendsTheWholeMessage() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        let root = try open(message, zinData: zinData)
        let sibling = try subForm(of: root, zinData: zinData)
        let cmd = AMSSetValueCommand(label: "Done", order: 0, showAsButton: true, visibilityConfig: nil,
                                     dataId: Int(Self.notesId), value: "Set", sendFullMessage: false, validateOnSend: false)

        XCTAssertEqual(ZinMessageSend.setValue(cmd, form: sibling, message: sibling.messageRoot.owningMessage,
                                               location: nil, zinData: zinData), .stayed)
        XCTAssertEqual(try text(sibling, Self.notesId).storedValue, "Set")
        XCTAssertEqual(try mapItems(Self.directKey, in: message.items).first { $0.id == Self.notesId }?.stringValue, "Set")
        let copy = try XCTUnwrap(try context.fetch(FetchDescriptor<ZinMessage>()).first(where: \.isPartialCopy))
        let posted = try Ams_Protos_PostMessageRequest(serializedBytes: XCTUnwrap(copy.pendingRequest)).message
        let sent = try XCTUnwrap(posted.data.items.first { $0.id == Self.directKey })
        XCTAssertEqual(sent.value.mapValue.items.first { $0.id == Self.notesId }?.value.stringValue, "Set")

        // validateOnSend checks the sub-form, where Notes is required.
        try text(sibling, Self.notesId).clearStoredValue()
        let checked = AMSSetValueCommand(label: "Check", order: 0, showAsButton: true, visibilityConfig: nil,
                                         dataId: Int(Self.stampId), value: "x", sendFullMessage: false, validateOnSend: true)
        guard case .invalid(let report) = ZinMessageSend.setValue(checked, form: sibling, message: message,
                                                                  location: nil, zinData: zinData) else {
            return XCTFail("the sub-form's own check fails")
        }
        XCTAssertTrue(report.contains("Notes"), report)
    }
}
