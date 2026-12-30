//
//  EntryEventRoutingTests.swift
//  TranssendTests
//
//  Which template's actions run for a JS event raised inside a list-card
//  entry — Mike's rule of 2026-09-28 (`AMSTemplate.jsEventHandler`): "try to
//  run local; if not local then try parent for the event; else do nothing.
//  That way it works both ways." The entry's own actions on its own data
//  first; else the nearest holder's, up to the form showing, on that
//  holder's data; else nothing. Android's routing (#20, #21, #239, #267) is
//  not copied.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class EntryEventRoutingTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let tallyId: Int32 = 9990
    private nonisolated static let whoId: Int32 = 9991

    // The parent, "Job".
    private nonisolated static let parentId: Int64 = 7101
    private nonisolated static let pTextId: Int32 = 100
    /// A parent field sharing the number of the child's CText.
    private nonisolated static let sharedId: Int32 = 200
    private nonisolated static let rowsId: Int32 = 110

    // The child, "Row".
    private nonisolated static let childId: Int64 = 7102
    private nonisolated static let cTextId: Int32 = 200
    private nonisolated static let cDateId: Int32 = 201
    private nonisolated static let cChoiceId: Int32 = 202
    private nonisolated static let cRangeId: Int32 = 203
    private nonisolated static let cListId: Int32 = 204
    private nonisolated static let cPhotoId: Int32 = 205
    private nonisolated static let cSignId: Int32 = 206
    private nonisolated static let cHintId: Int32 = 207
    private nonisolated static let leavesId: Int32 = 210

    // The grandchild, "Leaf".
    private nonisolated static let leafId: Int64 = 7103
    private nonisolated static let gTextId: Int32 = 300

    /// Every template's script is the root's (the 2.03 Insert New fix), so
    /// the functions live there. `tag` appends the running template's Who
    /// to that template's Tally: the letter says whose data it read, and
    /// where it landed says whose data it wrote. `stampP` writes the
    /// parent's own PText field, which only the parent has.
    private nonisolated static let script = """
        function tag(m) { return { data: { Tally: (m.Tally || '') + m.Who } }; }
        function stampP(m) { return { data: { PText: 'set by ' + m.Who } }; }
        """

    /// An action running `function` (`tag` unless named): on a value change
    /// of `dataIds`, or on the named event `named`.
    private func tagOn(_ dataIds: [Int32] = [], named: String? = nil, running function: String = "tag") -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = function
        var e = Ams_Protos_Template.Event()
        if let named {
            e.type = .named
            e.sourceEventName = named
        } else {
            e.type = .valueChange
            e.sourceDataID = dataIds
        }
        a.event = e
        return a
    }

    private func meta(_ id: Int32, _ key: String) -> Ams_Protos_MetaData {
        var m = Ams_Protos_MetaData()
        m.dataID = id
        m.key = key
        return m
    }

    private func text(_ id: Int32, _ label: String, visibility: Ams_Protos_Template.VisibilityConfig? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = .singleLine
        if let visibility { f.visibility = visibility }
        return f
    }

    private func card(_ name: String) -> Ams_Protos_Template.FormCard {
        var c = Ams_Protos_Template.FormCard()
        c.name = name
        c.root = true
        c.externalID = 1
        c.order = 1
        return c
    }

    /// An embeddable list card holding `child`, at card id 3, and the field
    /// that embeds it.
    private func embedded(_ label: String, dataId: Int32, child: Int64) -> (Ams_Protos_Template.ListCard, Ams_Protos_Template.EmbeddedListCardField) {
        var lc = Ams_Protos_Template.ListCard()
        lc.name = label
        lc.root = false
        lc.externalLabel = label
        lc.externalID = 3
        lc.order = 3
        lc.dataID = dataId
        lc.childTemplateNumericID = child
        lc.childTemplateID = "er-\(child)"
        lc.embedable = true
        lc.allowEdit = true
        lc.allowAdd = true
        var f = Ams_Protos_Template.EmbeddedListCardField()
        f.label = label
        f.externalLabel = label
        f.externalID = dataId
        f.dataID = dataId
        f.order = 900
        f.listCardID = 3
        return (lc, f)
    }

    private func template(_ name: String, id: Int64, root: Bool) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = name
        pb.externalID = "er-\(id)"
        pb.externalNumericID = id
        pb.root = root
        pb.metaData = [meta(Self.tallyId, "Tally"), meta(Self.whoId, "Who")]
        return pb
    }

    /// Shown while CText is "show", cleared when it hides.
    private func shownWhileShow() -> Ams_Protos_Template.VisibilityConfig {
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = Self.cTextId
        rule.valueType = .string
        rule.stringValue = "show"
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [rule]
        vis.clearValueOnHide_p = true
        return vis
    }

    private func decoded(_ pb: Ams_Protos_Template) throws -> AMSTemplate {
        try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    /// "Job" embedding one "Row" entry, which embeds one "Leaf" entry, each
    /// template registering the actions given. Built as a message's entries
    /// are, parented, and each told who it is.
    private func tree(parent: [Ams_Protos_Template.Action] = [], child: [Ams_Protos_Template.Action] = [],
                      leaf: [Ams_Protos_Template.Action] = []) throws -> (p: AMSTemplate, c: AMSTemplate, g: AMSTemplate) {
        var ppb = template("Job", id: Self.parentId, root: true)
        ppb.jsFunctions = Self.script
        var pCard = card("Job")
        pCard.textFields = [text(Self.pTextId, "PText"), text(Self.sharedId, "Shared")]
        let (rows, rowsField) = embedded("Rows", dataId: Self.rowsId, child: Self.childId)
        pCard.embeddedListCardFields = [rowsField]
        ppb.formCards = [pCard]
        ppb.listCards = [rows]
        ppb.action = parent

        var cpb = template("Row", id: Self.childId, root: false)
        var cCard = card("Row")
        cCard.textFields = [text(Self.cTextId, "CText"), text(Self.cHintId, "Hint", visibility: shownWhileShow())]
        var date = Ams_Protos_Template.DateField()
        date.label = "CDate"; date.externalLabel = "CDate"; date.externalID = Self.cDateId; date.dataID = Self.cDateId
        date.order = Self.cDateId; date.dateType = .date
        var choice = Ams_Protos_Template.ChoiceGroupField()
        choice.label = "CChoice"; choice.externalLabel = "CChoice"; choice.externalID = Self.cChoiceId
        choice.dataID = Self.cChoiceId; choice.order = Self.cChoiceId; choice.type = .popup; choice.choices = ["A", "B"]
        var range = Ams_Protos_Template.RangeField()
        range.label = "CRange"; range.externalLabel = "CRange"; range.externalID = Self.cRangeId; range.dataID = Self.cRangeId
        range.order = Self.cRangeId; range.minValue = 0; range.maxValue = 10; range.initialValue = 3
        var list = Ams_Protos_Template.ListField()
        list.label = "CList"; list.externalLabel = "CList"; list.externalID = Self.cListId; list.dataID = Self.cListId
        list.order = Self.cListId; list.numericListID = 424242
        var photo = Ams_Protos_Template.MediaField()
        photo.label = "CPhoto"; photo.externalLabel = "CPhoto"; photo.externalID = Self.cPhotoId; photo.dataID = Self.cPhotoId
        photo.order = Self.cPhotoId; photo.type = .image
        var sign = photo
        sign.label = "CSign"; sign.externalLabel = "CSign"; sign.externalID = Self.cSignId; sign.dataID = Self.cSignId
        sign.order = Self.cSignId; sign.type = .signature
        var button = Ams_Protos_Template.ButtonField()
        button.label = "Go"; button.externalID = 208; button.order = 208; button.action = .event; button.eventName = "go"
        cCard.dateFields = [date]
        cCard.choiceGroupFields = [choice]
        cCard.rangeFields = [range]
        cCard.listFields = [list]
        cCard.mediaFields = [photo, sign]
        cCard.buttonFields = [button]
        let (leaves, leavesField) = embedded("Leaves", dataId: Self.leavesId, child: Self.leafId)
        cCard.embeddedListCardFields = [leavesField]
        cpb.formCards = [cCard]
        cpb.listCards = [leaves]
        cpb.action = child

        var gpb = template("Leaf", id: Self.leafId, root: false)
        var gCard = card("Leaf")
        gCard.textFields = [text(Self.gTextId, "GText")]
        gpb.formCards = [gCard]
        gpb.action = leaf

        let p = try decoded(ppb)
        p.adoptStatus(of: nil)
        let c = try decoded(cpb)
        let rowsCard = try XCTUnwrap(p.getAllListCards().first)
        c.prepareAsNewEntry(of: p, in: rowsCard, zinData: nil)
        rowsCard.append(c)
        let g = try decoded(gpb)
        let leavesCard = try XCTUnwrap(c.getAllListCards().first)
        g.prepareAsNewEntry(of: c, in: leavesCard, zinData: nil)
        leavesCard.append(g)
        p.metaWithId(Int(Self.whoId))?.stringValue = "P"
        c.metaWithId(Int(Self.whoId))?.stringValue = "C"
        g.metaWithId(Int(Self.whoId))?.stringValue = "G"
        return (p, c, g)
    }

    private func tally(_ template: AMSTemplate) -> String {
        guard let meta = template.metaWithId(Int(Self.tallyId)), meta.hasValue else { return "" }
        return meta.stringValue
    }

    private func tallies(_ t: (p: AMSTemplate, c: AMSTemplate, g: AMSTemplate)) -> [String] {
        [tally(t.p), tally(t.c), tally(t.g)]
    }

    // MARK: - (a)–(c) One level: local, then the parent, then nothing

    /// (a) The entry registers an action for the change: only the entry's
    /// runs, on the entry's data, though the parent registers one too.
    func testAnEntryThatDeclaresTheEventRunsItAlone() throws {
        let t = try tree(parent: [tagOn([Self.cTextId])], child: [tagOn([Self.cTextId])])
        t.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["", "C", ""])
    }

    /// (b) It doesn't, the parent does for the same dataId: the parent's
    /// runs, on the parent's data, and its result lands in the parent. The
    /// key is the number raised, matched against the parent's actions — not
    /// a parent field found by it, whose pending code-write mark must not
    /// swallow the entry's change.
    func testAnEntryThatDoesNotDeclareItFallsBackToTheParent() throws {
        let t = try tree(parent: [tagOn([Self.cTextId])])
        let shared = try XCTUnwrap(t.p.fieldWithDataId(Int(Self.sharedId)))
        t.p.willWriteProgrammatically(shared, newValue: ZinSetUp.stringValue(of: shared, temp: t.p) ?? "")

        t.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["P", "", ""])
        XCTAssertNotNil(t.p.programmaticWrites[Int(Self.sharedId)], "the parent's own mark is left for its own field")

        // A change the entry's code made and already raised answers the
        // whole event: no fallback runs for it.
        let cText = try XCTUnwrap(t.c.fieldWithDataId(Int(Self.cTextId)) as? AMSTextField)
        cText.stringValue = "written"
        t.c.willWriteProgrammatically(cText, newValue: "written")
        t.c.onJSvalue(dataId: Int(Self.cTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["P", "", ""])
    }

    /// (c) Neither registers one: nothing runs, and the entry's rules still
    /// settle — here clearing a field that hid, whose own change the parent
    /// then takes, as it registers that one.
    func testWhenNoTemplateDeclaresItNothingRunsButRulesSettle() throws {
        let t = try tree(parent: [tagOn([9999])])
        t.c.primeVisibilityState()
        let cText = try XCTUnwrap(t.c.fieldWithDataId(Int(Self.cTextId)) as? AMSTextField)
        let hint = try XCTUnwrap(t.c.fieldWithDataId(Int(Self.cHintId)) as? AMSTextField)
        XCTAssertEqual(hint.lastKnownVisible, false)

        cText.stringValue = "show"
        t.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["", "", ""])
        XCTAssertEqual(hint.lastKnownVisible, true)

        // The clear-on-hide's change goes by the same rule.
        let clearing = try tree(parent: [tagOn([Self.cHintId])])
        clearing.c.primeVisibilityState()
        let text = try XCTUnwrap(clearing.c.fieldWithDataId(Int(Self.cTextId)) as? AMSTextField)
        let cleared = try XCTUnwrap(clearing.c.fieldWithDataId(Int(Self.cHintId)) as? AMSTextField)
        text.stringValue = "show"
        clearing.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: clearing.p)
        cleared.stringValue = "typed"
        text.stringValue = "hide"
        clearing.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: clearing.p)
        XCTAssertNil(cleared.storedValue)
        XCTAssertEqual(tallies(clearing), ["P", "", ""])
    }

    // MARK: - (d) Depth 2, up to the form showing

    /// (d) A grandchild's change: its own, else its entry's, else the form
    /// showing — nearest first, and never past the form showing.
    func testAGrandchildWalksUpNearestFirstAndStopsAtTheFormShowing() throws {
        let gText = Int(Self.gTextId)
        let all = try tree(parent: [tagOn([Self.gTextId])], child: [tagOn([Self.gTextId])], leaf: [tagOn([Self.gTextId])])
        all.g.onJSuserEdit(dataId: gText, zinData: nil, displayed: all.p)
        XCTAssertEqual(tallies(all), ["", "", "G"])

        let middle = try tree(parent: [tagOn([Self.gTextId])], child: [tagOn([Self.gTextId])])
        middle.g.onJSuserEdit(dataId: gText, zinData: nil, displayed: middle.p)
        XCTAssertEqual(tallies(middle), ["", "C", ""], "the nearest holder, on its data")

        let top = try tree(parent: [tagOn([Self.gTextId])])
        top.g.onJSuserEdit(dataId: gText, zinData: nil, displayed: top.p)
        XCTAssertEqual(tallies(top), ["P", "", ""])

        // The entry pushed as a form of its own: the walk ends there.
        top.g.onJSuserEdit(dataId: gText, zinData: nil, displayed: top.c)
        XCTAssertEqual(tallies(top), ["P", "", ""], "nothing above the form showing runs")

        // No form given: up to the message's own form.
        top.g.onJSuserEdit(dataId: gText, zinData: nil)
        XCTAssertEqual(tallies(top), ["PP", "", ""])
        XCTAssertTrue(top.g.jsEventHandler(for: .valueChange(dataId: gText), displayed: nil) === top.p)
    }

    // MARK: - (e) Every field type alike

    /// (e) A date, choice, range, list, photo or signature change in an
    /// entry goes the same way as text: the entry's own action first, the
    /// parent's otherwise — not Android's text-only exception.
    func testEveryFieldTypeInAnEntryFollowsTheSameRule() throws {
        let ids = [Self.cDateId, Self.cChoiceId, Self.cRangeId, Self.cListId, Self.cPhotoId, Self.cSignId]
        let toParent = try tree(parent: [tagOn(ids)])
        for id in ids {
            toParent.c.onJSvalue(dataId: Int(id), zinData: nil, displayed: toParent.p)
        }
        XCTAssertEqual(tallies(toParent), ["PPPPPP", "", ""])

        let local = try tree(parent: [tagOn(ids)], child: [tagOn(ids)])
        for id in ids {
            local.c.onJSvalue(dataId: Int(id), zinData: nil, displayed: local.p)
        }
        XCTAssertEqual(tallies(local), ["", "CCCCCC", ""])

        // Done on the date already there, and the same row picked again,
        // which raise their change themselves; the chooser raises it for
        // the form it was opened from.
        let confirmed = try tree(parent: [tagOn([Self.cDateId, Self.cListId])])
        let date = try XCTUnwrap(confirmed.c.fieldWithDataId(Int(Self.cDateId)) as? AMSDateField)
        date.longValue = 1_700_000_000_000
        date.confirm(1_700_000_000_000, zinData: nil, displayed: confirmed.p)
        XCTAssertEqual(tally(confirmed.p), "P")
        let list = try XCTUnwrap(confirmed.c.fieldWithDataId(Int(Self.cListId)) as? AMSListField)
        list.chooserForm = confirmed.c
        var row = ListItem()
        row.items = [MessageItem(id: 1, key: "Code", type: .STRING, stringValue: "A", stringArrayValue: [], intValue: 0,
                                 intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])]
        list.confirmPick(row, in: nil, zinData: nil)
        list.confirmPick(row, in: nil, zinData: nil)
        XCTAssertEqual(tally(confirmed.p), "P", "opened from the entry's own form: nothing above it")
        list.chooserForm = confirmed.p
        list.confirmPick(row, in: nil, zinData: nil)
        XCTAssertEqual(tally(confirmed.p), "PP")
        XCTAssertEqual(tally(confirmed.c), "")
    }

    /// The changes an embedded entry's build raises — its popup's default —
    /// go by the rule too, when the form showing builds its card.
    func testAnEmbeddedEntrysBuildRaisesItsChangesByTheRule() throws {
        let t = try tree(parent: [tagOn([Self.cChoiceId])])
        t.p.onCardRendered(try XCTUnwrap(t.p.rootCard()), editable: true, zinData: nil, displayed: t.p)
        XCTAssertFalse(tally(t.p).isEmpty)
        XCTAssertTrue(tally(t.p).allSatisfy { $0 == "P" }, tally(t.p))
        XCTAssertEqual(tally(t.c), "")

        let local = try tree(parent: [tagOn([Self.cChoiceId])], child: [tagOn([Self.cChoiceId])])
        local.p.onCardRendered(try XCTUnwrap(local.p.rootCard()), editable: true, zinData: nil, displayed: local.p)
        XCTAssertEqual(tally(local.p), "")
        XCTAssertFalse(tally(local.c).isEmpty)
    }

    /// Several changes raised together on an entry: each id finds its own
    /// template, in order.
    func testABatchOfChangesOnAnEntrySplitsByWhoDeclaresEach() throws {
        let t = try tree(parent: [tagOn([Self.cTextId])], child: [tagOn([Self.cDateId])])
        t.c.dispatchValueChanges([Int(Self.cTextId), Int(Self.cDateId), Int(Self.cTextId), Int(Self.cRangeId)],
                                 zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["PP", "C", ""])
    }

    // MARK: - (f) Named events from buttons and commands

    /// (f) A button field in an entry, or a command on its pushed form,
    /// raises its named event by the same rule.
    func testANamedEventInAnEntryFollowsTheSameRule() throws {
        let toParent = try tree(parent: [tagOn(named: "go")])
        let button = try XCTUnwrap(toParent.c.getAllFields().first { $0 is AMSButtonField } as? AMSButtonField)
        let name = try XCTUnwrap(button.firesNamedEvent)
        button.rootTemp?.onJSnamed(eventName: name, zinData: nil, displayed: toParent.p)
        XCTAssertEqual(tallies(toParent), ["P", "", ""])

        let local = try tree(parent: [tagOn(named: "go")], child: [tagOn(named: "go")])
        local.c.onJSnamed(eventName: "go", zinData: nil, displayed: local.p)
        XCTAssertEqual(tallies(local), ["", "C", ""])

        // The entry's pushed form's action command: that form is the one
        // showing, and a named event goes on below it to the form it was
        // pushed from (GRADLE_9_CHILDLISTS 86e7dd0d).
        toParent.c.onJSnamed(eventName: "go", zinData: nil, displayed: toParent.c)
        XCTAssertEqual(tallies(toParent), ["PP", "", ""])

        let none = try tree(parent: [tagOn(named: "other")])
        none.c.onJSnamed(eventName: "go", zinData: nil, displayed: none.p)
        XCTAssertEqual(tallies(none), ["", "", ""])
    }

    /// (b) continued: what the parent's JS wrote, running for the entry,
    /// lands in the parent and is marked there, so the parent's view
    /// reporting the write runs nothing again — though the parent listens on
    /// that field too — as a "js result change" is never fed back into JS
    /// (EditMessageUtils.kt:766). A real edit there afterwards still runs.
    func testWhatTheParentWritesForAnEntryIsMarkedSoNothingRunsTwice() throws {
        let t = try tree(parent: [tagOn([Self.cTextId], running: "stampP"), tagOn([Self.pTextId])])
        let pText = try XCTUnwrap(t.p.fieldWithDataId(Int(Self.pTextId)) as? AMSTextField)

        t.c.onJSuserEdit(dataId: Int(Self.cTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(pText.storedValue, "set by P", "the parent's function, on the parent's data")
        XCTAssertEqual(tallies(t), ["", "", ""])

        t.p.onJSvalue(dataId: Int(Self.pTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["", "", ""], "the write's own report is answered by its mark")
        t.p.onJSuserEdit(dataId: Int(Self.pTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["P", "", ""])
    }

    // MARK: - The screens hand their form on

    /// Through the real screen: an entry's pushed form hands itself to its
    /// fields as the form showing, so a change there that the entry doesn't
    /// listen for stops at it, though its parent listens on that dataId —
    /// where a screen that handed nothing on would let the walk run on to
    /// the message's own form. The entry's own action, raised the same way,
    /// runs.
    func testAnEntrysPushedFormIsTheFormItsFieldsRaiseTheirChangesFor() throws {
        let t = try tree(parent: [tagOn([Self.cTextId, Self.cDateId])], child: [tagOn([Self.cDateId])])
        let zinData = ZinData()
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: EntryFormHost(zinData: zinData)
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }

        zinData.path.append(Route.templatesDetail(t.c, nil))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(t.c.isLive(cardId: try XCTUnwrap(t.c.rootCard()).cardId), "the entry's form is showing")
        XCTAssertEqual(tallies(t), ["", "", ""])

        let date = try XCTUnwrap(t.c.fieldWithDataId(Int(Self.cDateId)) as? AMSDateField)
        date.longValue = 1_700_000_000_000
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(tallies(t), ["", "C", ""], "the entry's own action, raised by its field's view")

        let text = try XCTUnwrap(t.c.fieldWithDataId(Int(Self.cTextId)) as? AMSTextField)
        text.stringValue = "typed"
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(tallies(t), ["", "C", ""], "nothing above the form showing runs")

        // The same change raised with no form given walks on to the parent.
        t.c.onJSvalue(dataId: Int(Self.cTextId), zinData: nil)
        XCTAssertEqual(tallies(t), ["P", "C", ""])
    }

    // MARK: - (h) The form's own events (#20)

    /// (h) A list card's menu command, a remote load's changes and a
    /// set-value on the form showing are the form's own: they run its JS on
    /// its data, as they always did here and Android's partition lookup
    /// drops.
    func testTheFormsOwnEventsRunItsJSWhileAListCardShows() throws {
        let t = try tree(parent: [tagOn([Self.pTextId]), tagOn(named: "menu")], child: [tagOn(named: "menu")])
        let rows = try XCTUnwrap(t.p.getAllListCards().first)
        t.p.onCardRendered(rows, editable: true, zinData: nil, displayed: t.p)

        t.p.onJSnamed(eventName: "menu", zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["P", "", ""])
        t.p.dispatchValueChanges([Int(Self.pTextId)], zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["PP", "", ""])
        t.p.putString("x", atDataId: Int(Self.pTextId))
        t.p.valueWrittenByCode(dataId: Int(Self.pTextId), zinData: nil, displayed: t.p)
        XCTAssertEqual(tallies(t), ["PPP", "", ""])
    }

    // MARK: - (g) The Daily Timesheet

    private func timesheet(_ fixture: String) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(fixture)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        return pb
    }

    private func today(hour: Int, minute: Int) -> Int64 {
        let d = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
        return Int64(d.timeIntervalSince1970) * 1000
    }

    /// (g) "Timesheet Hour Entry" registers calculateHours itself, which only
    /// its parent defines: it runs in the entry, on the entry's data, whether
    /// raised from its table row or its own form; the parent's Hrs Total
    /// link still sums the entries.
    func testTheDailyTimesheetStillCalculatesHoursInTheEntry() throws {
        let parent = try decoded(timesheet("3. Daily Timesheet_proto.txt"))
        parent.adoptStatus(of: nil)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        var entries: [AMSTemplate] = []
        for (start, finish) in [((7, 0), (12, 0)), ((12, 30), (16, 0))] {
            let entry = try decoded(timesheet("Timesheet Hour Entry_proto.txt"))
            entry.prepareAsNewEntry(of: parent, in: card, zinData: nil)
            card.append(entry)
            entries.append(entry)
            AMSTemplate.renderTableRows(card.templates, editable: true, zinData: nil, displayed: parent)
            XCTAssertEqual((entry.fieldWithDataId(12) as? AMSTextField)?.stringValue, "0", "the Break default's change")
            (entry.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: start.0, minute: start.1)
            entry.onJSvalue(dataId: 5, zinData: nil, displayed: parent)
            (entry.fieldWithDataId(6) as? AMSDateField)?.longValue = today(hour: finish.0, minute: finish.1)
            entry.onJSvalue(dataId: 6, zinData: nil, displayed: entry)
        }
        XCTAssertEqual((entries[0].fieldWithDataId(12) as? AMSTextField)?.stringValue, "5.00")
        XCTAssertEqual((entries[1].fieldWithDataId(12) as? AMSTextField)?.stringValue, "3.50")
        XCTAssertTrue(entries[0].jsEventHandler(for: .valueChange(dataId: 5), displayed: parent) === entries[0])

        parent.onJSlink(dataId: 91, zinData: nil, displayed: parent)
        XCTAssertEqual((parent.fieldWithDataId(45) as? AMSTextField)?.stringValue, "8.50")
    }
}

/// The app's navigation in miniature, resolving the detail route to the real
/// screen.
private struct EntryFormHost: View {
    @Bindable var zinData: ZinData

    var body: some View {
        NavigationStack(path: $zinData.path) {
            Text("root")
                .navigationDestination(for: Route.self) { route in
                    if case .templatesDetail(let template, let message) = route {
                        ZinTemplateDetailView(template: template, message: message)
                    } else {
                        Text("sub-screen")
                    }
                }
        }
    }
}
