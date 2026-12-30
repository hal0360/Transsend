//
//  InlineEmbeddedTests.swift
//  TranssendTests
//
//  List-card entries drawn in place, against Android's two builders for
//  them: a list card that edits inline (`ListEditItemAdapter`,
//  ListCardRecyclerFragment.kt:280-756) — every entry open, its label rows by
//  `shouldCreateLabelView`, bare inputs, stored text only, no list record,
//  each field by its own rule — and an embedded card that isn't a table
//  (AMSUIEmbeddedListCard.kt:96-112) — its entries' fields laid out as a
//  form's, no label of its own, read-only down the nesting as its container
//  is, never hidden.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class InlineEmbeddedTests: XCTestCase {

    // MARK: - Builders

    private func text(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                      showLabel: Bool = true) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        f.showLabel = showLabel
        return f
    }

    private func media(_ id: Int32, _ label: String, type: Ams_Protos_Template.MediaField.TypeEnum) -> Ams_Protos_Template.MediaField {
        var f = Ams_Protos_Template.MediaField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        f.showLabel = true
        return f
    }

    /// Shown only while `dataId` holds "show".
    private func shownWhileShow(_ dataId: Int32) -> Ams_Protos_Template.VisibilityConfig {
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = dataId
        rule.valueType = .string
        rule.stringValue = "show"
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [rule]
        return vis
    }

    private func card(_ name: String) -> Ams_Protos_Template.FormCard {
        var c = Ams_Protos_Template.FormCard()
        c.name = name
        c.root = true
        c.externalID = 1
        c.order = 1
        return c
    }

    private func decoded(_ pb: Ams_Protos_Template) throws -> AMSTemplate {
        try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    /// One template whose root card holds one field of every kind the label
    /// rule tells apart, and an embeddable list card (id 3) with the field
    /// that embeds it.
    private func everyKind() throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Kinds"
        pb.externalID = "ie-1"
        pb.externalNumericID = 7301
        pb.root = true
        var c = card("Kinds")
        var readOnly = text(3, "ReadOnly")
        readOnly.isReadOnly = true
        c.textFields = [text(1, "Typed"), text(2, "Shown", type: .string), readOnly,
                        text(4, " "), text(5, "Unlabelled", showLabel: false),
                        text(6, "Secret", type: .password)]
        c.mediaFields = [media(10, "Picture", type: .display), media(11, "Photo", type: .image)]
        var separator = Ams_Protos_Template.SeparatorField()
        separator.label = "Part B"
        separator.externalID = 20
        separator.order = 20
        separator.showLabel = true
        c.separatorFields = [separator]
        var button = Ams_Protos_Template.ButtonField()
        button.label = "Go"
        button.externalID = 21
        button.order = 21
        button.showLabel = true
        c.buttonFields = [button]
        var choice = Ams_Protos_Template.ChoiceGroupField()
        choice.label = "Pick"; choice.externalLabel = "Pick"; choice.externalID = 22; choice.dataID = 22
        choice.order = 22; choice.type = .popup; choice.choices = ["A", "B"]; choice.showLabel = true
        c.choiceGroupFields = [choice]
        var list = Ams_Protos_Template.ListField()
        list.label = "Job"; list.externalLabel = "Job"; list.externalID = 23; list.dataID = 23
        list.order = 23; list.numericListID = 424242; list.showLabel = true; list.showDetailInSelection = true
        c.listFields = [list]
        var lc = Ams_Protos_Template.ListCard()
        lc.name = "Rows"; lc.root = false; lc.externalLabel = "Rows"; lc.externalID = 3; lc.order = 3
        lc.dataID = 30; lc.childTemplateNumericID = 7302; lc.childTemplateID = "ie-2"; lc.embedable = true
        var embedded = Ams_Protos_Template.EmbeddedListCardField()
        embedded.label = "Rows"; embedded.externalLabel = "Rows"; embedded.externalID = 30; embedded.dataID = 30
        embedded.order = 30; embedded.listCardID = 3; embedded.showLabel = true
        c.embeddedListCardFields = [embedded]
        pb.formCards = [c]
        pb.listCards = [lc]
        let template = try decoded(pb)
        template.adoptStatus(of: nil)
        return template
    }

    private func field(_ template: AMSTemplate, _ id: Int) throws -> AMSField {
        try XCTUnwrap(template.getAllFields().first { $0.fieldId == id })
    }

    // MARK: - Label rows (#244, #240)

    /// Android's `shouldCreateLabelView`: in the inline editor an input
    /// shows no label row (its label goes in the box), text it only shows
    /// does, a display picture and an embedded card never do, and every
    /// other field with a label to show does. A separator's label is drawn
    /// once, by the separator, over its rule.
    func testInlineLabelRowsFollowShouldCreateLabelView() throws {
        let t = try everyKind()
        let inline = ZinEntryContext.inlineListCard
        XCTAssertFalse(inline.showsLabel(try field(t, 1), editable: true), "an input is labelled in its box")
        XCTAssertFalse(inline.showsLabel(try field(t, 6), editable: true), "a password input too")
        XCTAssertTrue(inline.showsLabel(try field(t, 1), editable: false), "shown as text on a read-only message")
        XCTAssertTrue(inline.showsLabel(try field(t, 2), editable: true), "a STRING field is text")
        XCTAssertTrue(inline.showsLabel(try field(t, 3), editable: true), "a read-only field is text")
        XCTAssertFalse(inline.showsLabel(try field(t, 4), editable: false), "nothing to show")
        XCTAssertFalse(inline.showsLabel(try field(t, 5), editable: false), "showLabel off")
        XCTAssertFalse(inline.showsLabel(try field(t, 10), editable: true), "a display picture has none")
        XCTAssertTrue(inline.showsLabel(try field(t, 11), editable: true))
        XCTAssertFalse(inline.showsLabel(try field(t, 20), editable: true), "the separator draws its own")
        XCTAssertTrue(inline.showsLabel(try field(t, 21), editable: true), "a button's label")
        XCTAssertTrue(inline.showsLabel(try field(t, 22), editable: true))
        XCTAssertTrue(inline.showsLabel(try field(t, 23), editable: true))
        XCTAssertFalse(inline.showsLabel(try field(t, 30), editable: true), "an embedded card has none")

        // A form, and an embedded card's entries, keep the header over an
        // input; nowhere does an embedded card get one.
        for context in [ZinEntryContext.form] {
            XCTAssertTrue(context.showsLabel(try field(t, 1), editable: true))
            XCTAssertFalse(context.showsLabel(try field(t, 10), editable: true))
            XCTAssertFalse(context.showsLabel(try field(t, 30), editable: true))
            XCTAssertFalse(context.showsLabel(try field(t, 20), editable: true))
        }
    }

    /// The embedded card's own label is never drawn, whatever showLabel
    /// holds (AMSUI.kt:279-286), so no Section header goes over its entries.
    func testAnEmbeddedCardFieldHasNoLabelOfItsOwn() throws {
        let embedded = try XCTUnwrap(try field(everyKind(), 30) as? AMSEmbeddedListCardField)
        XCTAssertTrue(embedded.showLabel, "the template's flag is kept")
        XCTAssertFalse(embedded.getShowLabel())
    }

    // MARK: - What a field shows inline (#246, #250, #252)

    /// The inline editor builds bare inputs — no leading icon, scan or dial
    /// — labelled in the box and above its text, with no counter, and plain
    /// read-only text; everywhere else keeps them. (Every input now shows
    /// its label in the empty box: FieldViewsTests.)
    func testTheInlineEditorDrawsBareTextFields() throws {
        let typed = try XCTUnwrap(try field(everyKind(), 1) as? AMSTextField)
        XCTAssertFalse(ZinEntryContext.inlineListCard.showsTextAccessories)
        XCTAssertTrue(ZinEntryContext.inlineListCard.floatsLabel(typed, editable: true))
        XCTAssertFalse(ZinEntryContext.inlineListCard.showsCharacterCount)
        XCTAssertFalse(ZinEntryContext.inlineListCard.linkifiesText)
        for context in [ZinEntryContext.form] {
            XCTAssertTrue(context.showsTextAccessories)
            XCTAssertFalse(context.floatsLabel(typed, editable: true), "its label is over it")
            XCTAssertTrue(context.showsCharacterCount, "form fields have Android's counter")
            XCTAssertTrue(context.linkifiesText)
        }
        XCTAssertFalse(ZinEntryContext.table.showsCharacterCount, "a table cell has none")
    }

    /// A list field in the inline editor shows the selection's text and
    /// Clear only, even with showDetailForSelection on.
    func testAnInlineListFieldShowsNoRecord() throws {
        let list = try XCTUnwrap(try field(everyKind(), 23) as? AMSListField)
        XCTAssertTrue(list.showDetailForSelection)
        XCTAssertFalse(ZinEntryContext.inlineListCard.showsListDetail(list))
        XCTAssertTrue(ZinEntryContext.form.showsListDetail(list))
    }

    /// Read-only text inline is only a STRING the entry holds: never the
    /// default text, nothing for a value of another type. A password stays
    /// masked where it has a value.
    func testInlineReadOnlyTextShowsOnlyAStoredString() throws {
        var pb = Ams_Protos_Template()
        pb.name = "Texts"
        pb.externalID = "ie-3"
        pb.externalNumericID = 7303
        pb.root = true
        var c = card("Texts")
        var shownOnly = text(1, "Note", type: .string)
        shownOnly.defaultText = "Default"
        shownOnly.displayOnly = true
        c.textFields = [shownOnly, text(2, "Secret", type: .password)]
        pb.formCards = [c]
        let t = try decoded(pb)
        let note = try XCTUnwrap(try field(t, 1) as? AMSTextField)
        let secret = try XCTUnwrap(try field(t, 2) as? AMSTextField)

        XCTAssertEqual(note.displayText, "Default", "a form shows the default meanwhile")
        XCTAssertEqual(note.inlineDisplayText, "", "the inline editor never does")
        note.stringValue = "Held"
        XCTAssertEqual(note.inlineDisplayText, "Held")
        note.hold(MessageItem(id: 1, key: "Note", type: .INT, stringValue: "", stringArrayValue: [], intValue: 5,
                              intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: []))
        XCTAssertEqual(note.displayText, "5", "a form shows the held value's text")
        XCTAssertEqual(note.inlineDisplayText, "", "the inline TextView takes only a STRING")

        XCTAssertEqual(secret.inlineDisplayText, "", "no value, nothing")
        secret.stringValue = "hunter2"
        XCTAssertEqual(secret.inlineDisplayText, SystemEnums.DefaultStrings.PasswordMask)
    }

    // MARK: - Visibility and layout (#249, #155)

    /// A field whose field set is hidden still shows in the inline editor,
    /// whose field-set rule is commented out; a form, an entry's child form
    /// among them, hides it. A field's own rule hides it everywhere.
    func testEntriesShowFieldsByTheirOwnRuleAlone() throws {
        var pb = Ams_Protos_Template()
        pb.name = "Sets"
        pb.externalID = "ie-4"
        pb.externalNumericID = 7304
        pb.root = true
        var c = card("Sets")
        var inSet = text(2, "InSet")
        inSet.fieldSetID = 77
        var own = text(3, "Own")
        own.visibility = shownWhileShow(1)
        c.textFields = [text(1, "Switch"), inSet, own]
        var set = Ams_Protos_Template.FieldSet()
        set.externalID = 77
        set.name = "Set"
        set.visibility = shownWhileShow(1)
        c.fieldSet = [set]
        pb.formCards = [c]
        let t = try decoded(pb)
        let inSetField = try field(t, 2)
        let ownField = try field(t, 3)

        XCTAssertFalse(ZinEntryContext.form.isShown(inSetField, groupsFieldSets: true), "a form hides it with its set")
        XCTAssertTrue(ZinEntryContext.form.isShown(inSetField, groupsFieldSets: false), "a record lays fields out alone")
        XCTAssertTrue(ZinEntryContext.inlineListCard.isShown(inSetField, groupsFieldSets: true))
        for context in [ZinEntryContext.form, .inlineListCard] {
            XCTAssertFalse(context.isShown(ownField, groupsFieldSets: context.groupsFieldSets(true)))
        }

        // The inline editor still groups a set's fields into a run.
        XCTAssertTrue(ZinEntryContext.inlineListCard.groupsFieldSets(false))
        XCTAssertTrue(ZinEntryContext.form.groupsFieldSets(true))
        XCTAssertFalse(ZinEntryContext.form.groupsFieldSets(false))

        // Next moves on by the same rule.
        let switchField = try field(t, 1)
        let rootCard = try XCTUnwrap(t.rootCard() as? AMSFormCard)
        XCTAssertEqual(ZinFocusOrder.next(after: switchField,
                                          in: ZinFocusOrder.fields(of: rootCard, context: .inlineListCard))?.fieldId, 2)
        XCTAssertNil(ZinFocusOrder.next(after: switchField, in: ZinFocusOrder.form(rootCard)),
                     "a form skips the hidden set and the hidden field")
        XCTAssertNil(ZinFocusOrder.next(after: switchField, in: ZinFocusOrder.fields(of: rootCard, context: .inlineListCard,
                                                                                       entriesReadOnly: true)),
                     "nothing takes typing in a card that doesn't edit")
    }

    /// The embedded field finds its card on the template holding it, or
    /// nothing, which then shows nothing — no "not found" text.
    func testAnEmbeddedFieldFindsItsCardOrNothing() throws {
        let t = try everyKind()
        let embedded = try XCTUnwrap(try field(t, 30) as? AMSEmbeddedListCardField)
        XCTAssertEqual(embedded.listCard?.cardId, 3)

        var pb = Ams_Protos_Template()
        pb.name = "Orphan"
        pb.externalID = "ie-5"
        pb.externalNumericID = 7305
        pb.root = true
        var c = card("Orphan")
        var orphan = Ams_Protos_Template.EmbeddedListCardField()
        orphan.label = "Gone"; orphan.externalID = 40; orphan.dataID = 40; orphan.order = 40; orphan.listCardID = 99
        c.embeddedListCardFields = [orphan]
        pb.formCards = [c]
        let lonely = try XCTUnwrap(try field(decoded(pb), 40) as? AMSEmbeddedListCardField)
        XCTAssertNil(lonely.listCard)
    }

    // MARK: - Read-only down the nesting (#154, #265)

    /// An embedded card's entries take edits only when the message does,
    /// the card allows it and the entries holding the card do: a read-only
    /// message or an allowEdit=false parent makes every grandchild input
    /// read-only, though the entries still show.
    func testEmbeddedEntriesAreReadOnlyAsTheirContainer() {
        XCTAssertTrue(ZinEmbeddedView.entriesEditable(messageEditable: true, containerReadOnly: false, allowEdit: true))
        XCTAssertFalse(ZinEmbeddedView.entriesEditable(messageEditable: false, containerReadOnly: false, allowEdit: true),
                       "a received or sent message")
        XCTAssertFalse(ZinEmbeddedView.entriesEditable(messageEditable: true, containerReadOnly: false, allowEdit: false),
                       "the card doesn't edit")
        // A grandchild card that edits, inside a child card that doesn't.
        let child = ZinEmbeddedView.entriesEditable(messageEditable: true, containerReadOnly: false, allowEdit: false)
        XCTAssertFalse(ZinEmbeddedView.entriesEditable(messageEditable: true, containerReadOnly: !child, allowEdit: true))
    }

    // MARK: - Binding an inline entry (#167)

    /// An inline entry is bound as a RecyclerView row is: once as any of its
    /// rows comes into view, again only once all of them have gone and one
    /// returns; back from a pushed screen that changed nothing in it, not
    /// at all; and once for its card's rebind while it shows.
    func testAnInlineEntryIsBoundOncePerShowing() throws {
        let presence = ZinEntryPresence()
        let entry = try everyKind()
        presence.entry = entry
        var binds = 0
        presence.bind = { binds += 1 }

        presence.partAppeared(depth: 0)
        presence.partAppeared(depth: 0)
        presence.partAppeared(depth: 0)
        XCTAssertEqual(binds, 1, "three rows, one entry")

        presence.partDisappeared(depth: 0)
        presence.partAppeared(depth: 0)
        XCTAssertEqual(binds, 1, "a row scrolled away and back while the rest showed")

        for _ in 0..<3 { presence.partDisappeared(depth: 0) }
        XCTAssertFalse(presence.isShown)
        presence.partAppeared(depth: 0)
        XCTAssertEqual(binds, 2, "scrolled away entirely, then back")

        presence.partDisappeared(depth: 1)
        presence.partAppeared(depth: 0)
        XCTAssertEqual(binds, 2, "back from a screen pushed on top that changed nothing")

        presence.rebindsChanged(to: 1)
        presence.rebindsChanged(to: 1)
        XCTAssertEqual(binds, 3, "the card's rebind, reported by every row, binds once")

        presence.partDisappeared(depth: 0)
        presence.rebindsChanged(to: 2)
        XCTAssertEqual(binds, 3, "not while off screen")
    }

    // MARK: - Hosted

    private var containers: [ModelContainer] = []

    /// The Daily Timesheet with its list card edited inline (no table, not
    /// embedded) or embedded flat in the root card, holding `rows` entries.
    private func timesheet(embedded: Bool, rows: Int, incoming: Bool = false, allowEdit: Bool = true,
                           horizontalSet: Bool = false) throws
        -> (zinData: ZinData, template: AMSTemplate, container: ModelContainer) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
            var opts = TextFormatDecodingOptions()
            opts.ignoreUnknownFields = true
            var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
            DailyTimesheetTests.convertForMobile(&pb)
            edit(&pb)
            return pb
        }
        let parent = try fixture("3. Daily Timesheet_proto.txt") { pb in
            pb.listCards[0].embedable = embedded
            pb.listCards[0].displayAsTable = false
            pb.listCards[0].allowEdit = allowEdit
            if embedded {
                let root = pb.formCards.firstIndex(where: { $0.root })!
                var field = Ams_Protos_Template.EmbeddedListCardField()
                field.label = "Entries"
                field.externalID = 9971
                field.dataID = 9971
                field.order = 1
                field.listCardID = pb.listCards[0].externalID
                if horizontalSet {
                    // The card alone in a horizontal field set, so it shares a row.
                    var set = Ams_Protos_Template.FieldSet()
                    set.externalID = 9972
                    set.name = "Row"
                    set.layoutHorizontal = true
                    pb.formCards[root].fieldSet.append(set)
                    field.fieldSetID = 9972
                }
                pb.formCards[root].embeddedListCardFields.append(field)
            }
        }
        let child = try fixture("Timesheet Hour Entry_proto.txt")
        for pb in [parent, child] {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: parent.externalNumericID, token: "",
                                 status: .newMessage)
        var hours = MessageItem(id: 41, key: "Timesheet", type: .MAPARRAY, stringValue: "", stringArrayValue: [], intValue: 0,
                                intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        hours.mapArrayValue = (0..<rows).map { _ in
            MapArray(items: [MessageItem(id: 12, key: "Hours", type: .STRING, stringValue: "1.00", stringArrayValue: [],
                                         intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0,
                                         mapArrayValue: [])])
        }
        message.items = [hours]
        message.incoming = incoming
        context.insert(message)
        let template = try XCTUnwrap(zinData.templateFor(numericId: parent.externalNumericID))
        _ = template.load(message, zinData: zinData)
        return (zinData, template, container)
    }

    private func show<V: View>(_ view: V, zinData: ZinData, container: ModelContainer, height: CGFloat? = nil) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        if let height { window.frame = CGRect(x: 0, y: 0, width: 402, height: height) }
        window.rootViewController = UIHostingController(rootView: EntriesHost(zinData: zinData, content: AnyView(view))
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        return window
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    /// An inline entry is drawn open and bound as it shows — its root card
    /// made live — with no concertina to open first. The timesheet entry is
    /// taller than the screen, so the second is bound only once it scrolls
    /// into view, as a RecyclerView row is.
    func testInlineEntriesAreBoundAsTheyShow() throws {
        let (zinData, template, container) = try timesheet(embedded: false, rows: 2)
        let listCard = try XCTUnwrap(template.getAllListCards().first)
        XCTAssertTrue(listCard.allowEdit)
        let (first, second) = (listCard.templates[0], listCard.templates[1])
        func isBound(_ entry: AMSTemplate) throws -> Bool { entry.isLive(cardId: try XCTUnwrap(entry.rootCard()).cardId) }
        XCTAssertFalse(try isBound(first))
        let window = try show(ZinListCardView(listCard: listCard).environment(\.displayedForm, template),
                              zinData: zinData, container: container)
        defer { close(window) }
        XCTAssertTrue(try isBound(first), "open, and bound as it came into view")
        XCTAssertFalse(try isBound(second), "still below the screen")
    }

    /// Flat embedded entries draw on a received message, where the card
    /// used to be disabled whole: nothing crashes and nothing is dropped.
    /// Every entry's fields are on screen, not shut in a concertina that
    /// can't be opened — each entry's "Job No:" list field was drawn, which
    /// hands it the form its chooser raises changes for.
    func testFlatEmbeddedEntriesRenderOnAReceivedMessage() throws {
        let (zinData, template, container) = try timesheet(embedded: true, rows: 2, incoming: true)
        XCTAssertFalse(template.messageEditable)
        try assertEveryEntryIsDrawn(template, zinData: zinData, container: container)
    }

    /// The same for a card that doesn't edit, on a draft: its entries take
    /// no edits but all show.
    func testFlatEmbeddedEntriesRenderInACardThatDoesNotEdit() throws {
        let (zinData, template, container) = try timesheet(embedded: true, rows: 2, allowEdit: false)
        XCTAssertTrue(template.messageEditable)
        XCTAssertFalse(try XCTUnwrap(template.getAllListCards().first).allowEdit)
        try assertEveryEntryIsDrawn(template, zinData: zinData, container: container)
    }

    /// An embedded card alone in a horizontal field set shares that row:
    /// its entries' fields are drawn there, stacked in one column (as the
    /// review's screenshot shows) rather than each taking a column.
    func testFlatEmbeddedEntriesRenderInAHorizontalFieldSet() throws {
        let (zinData, template, container) = try timesheet(embedded: true, rows: 2, horizontalSet: true)
        let root = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        XCTAssertTrue(try XCTUnwrap(root.fieldRuns().first { run in run.fields.contains { $0 is AMSEmbeddedListCardField } })
            .isHorizontal)
        try assertEveryEntryIsDrawn(template, zinData: zinData, container: container)
    }

    /// The device's Job list, which the entries' "Job No:" field reads: a
    /// list field whose list the device hasn't got draws nothing there
    /// (AMSUIListField.kt:143-147), and so is never handed its form.
    private func storeJobList(_ zinData: ZinData) {
        var code = Ams_Protos_Template.TextField()
        code.label = "Job"; code.externalLabel = "Job"; code.externalID = 1; code.dataID = 1; code.type = .singleLine
        var rowCard = Ams_Protos_Template.FormCard()
        rowCard.name = "Job"; rowCard.externalID = 1; rowCard.root = true; rowCard.textFields = [code]
        var row = Ams_Protos_Template()
        row.name = "JobRow"; row.externalID = "ie-job-row"; row.externalNumericID = 7390; row.root = true
        row.formCards = [rowCard]
        var list = Ams_Protos_List()
        list.name = "Jobs"; list.externalID = "7551817c-12be-45a4-bfbb-bd5890511036"
        list.externalNumericID = 3368378763109816570
        list.identityClassType = .string; list.identityFieldID = 1
        list.template = [row]
        var items = Ams_Protos_ListItems()
        items.listID = list.externalID
        var res = Ams_Protos_ListDownloadResponse()
        res.lists = [list]
        res.items = [items]
        XCTAssertNil(zinData.storeLists(res))
    }

    private func assertEveryEntryIsDrawn(_ template: AMSTemplate, zinData: ZinData, container: ModelContainer,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let root = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        let entries = try XCTUnwrap(template.getAllListCards().first).templates
        XCTAssertEqual(entries.count, 2, file: file, line: line)
        let jobFields = try entries.map { entry in
            try XCTUnwrap(entry.getAllFields().first { $0.dataId == 7 } as? AMSListField)
        }
        XCTAssertTrue(jobFields.allSatisfy { $0.chooserForm == nil })
        storeJobList(zinData)
        template.onCardRendered(root, editable: template.messageEditable, zinData: zinData, displayed: template)
        // Tall enough for both entries, as a Form draws only what is in view.
        let window = try show(Form { ZinFormCardView(formCard: root) }.environment(\.displayedForm, template),
                              zinData: zinData, container: container, height: 8000)
        defer { close(window) }
        for job in jobFields {
            XCTAssertTrue(job.chooserForm === template, "the entry's fields are drawn", file: file, line: line)
        }
    }

    // MARK: - Fixes from review

    /// The inline editor's hint floats above the text once there is some,
    /// as a TextInputLayout's does, so a filled input keeps its label; in
    /// the empty box it is the prompt alone. Where the label isn't the hint
    /// (a form's header), nothing floats.
    func testAnInlineInputKeepsItsLabelOnceFilled() {
        XCTAssertNil(ZinTextFieldView.floatingLabel(prompt: "Hours", text: ""), "empty: the label is in the box")
        XCTAssertEqual(ZinTextFieldView.floatingLabel(prompt: "Hours", text: "8"), "Hours")
        XCTAssertNil(ZinTextFieldView.floatingLabel(prompt: "", text: "8"), "a form labels it above the box")
    }

    /// An entry of a root card with no fields draws neither its Delete nor
    /// its rule (ListCardRecyclerFragment.kt:295); any field brings both.
    func testAnInlineEntryWithNoFieldsDrawsNoFooter() throws {
        let t = try everyKind()
        let root = try XCTUnwrap(t.rootCard() as? AMSFormCard)
        XCTAssertTrue(ZinInlineEntryView.drawsFooter(root))
        let empty = AMSFormCard(name: "Empty", cardId: 99, root: true, order: 1, visibilityConfig: nil, commands: [],
                                showSendCommand: false, showSaveDraftCommand: false, titleItems: nil,
                                fields: [], fieldSets: nil)
        XCTAssertFalse(ZinInlineEntryView.drawsFooter(empty))
    }


}

/// A screen on a navigation stack, as the form shows its cards.
private struct EntriesHost: View {
    @Bindable var zinData: ZinData
    let content: AnyView

    var body: some View {
        NavigationStack(path: $zinData.path) {
            content
                .navigationDestination(for: Route.self) { _ in Text("sub-screen") }
        }
    }
}
