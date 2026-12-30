//
//  FormStructureTabsTests.swift
//  TranssendTests
//
//  A form's structure as Android lays it out: cards as tabs only when the
//  template says so, titled by their title templates, with TAB_NAVIGATION
//  for a real tab change alone; field-set runs; fields and commands of equal
//  order in Android's sequence; and a read-only text field's UIStyle and
//  conditional styles.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class FormStructureTabsTests: XCTestCase {

    // MARK: - Builders

    /// Metadata the scripts here append a letter to.
    private static let tallyId: Int32 = 9990
    /// Metadata a visibility or style rule reads.
    private static let flagId: Int32 = 9991

    private var containers: [ModelContainer] = []

    private func textField(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                           order: Int32? = nil, fieldSet: Int32? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        if let order { f.order = order }
        f.type = type
        if let fieldSet { f.fieldSetID = fieldSet }
        return f
    }

    private func formCard(_ id: Int32, _ name: String, root: Bool = false,
                          _ fields: [Ams_Protos_Template.TextField] = []) -> Ams_Protos_Template.FormCard {
        var card = Ams_Protos_Template.FormCard()
        card.name = name
        card.externalID = id
        card.order = id
        card.root = root
        card.textFields = fields
        return card
    }

    private func listCard(_ id: Int32, _ name: String, embeddable: Bool) -> Ams_Protos_Template.ListCard {
        var list = Ams_Protos_Template.ListCard()
        list.name = name
        list.externalLabel = name
        list.externalID = id
        list.order = id
        list.dataID = 800 + id
        list.childTemplateNumericID = 77
        list.childTemplateID = "fst-child"
        list.embedable = embeddable
        list.root = false
        return list
    }

    /// Shown while the flag metadata reads `value`.
    private func shownWhileFlag(is value: String) -> Ams_Protos_Template.VisibilityConfig {
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = Self.flagId
        rule.valueType = .string
        rule.stringValue = value
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [rule]
        return vis
    }

    /// `letter` appended to the tally whenever `event` fires.
    private func tally(_ pb: inout Ams_Protos_Template, _ letter: String, on event: Ams_Protos_Template.Event.TypeEnum,
                       dataIds: [Int32] = [], cardIds: [Int32] = []) {
        let name = "tally\(letter)\(event.rawValue)"
        pb.jsFunctions += "\nfunction \(name)(m) { return { data: { Tally: (m.Tally || '') + '\(letter)' } }; }"
        var action = Ams_Protos_Template.Action()
        action.type = .jsFunction
        action.jsFunctionName = name
        var e = Ams_Protos_Template.Event()
        e.type = event
        e.sourceDataID = dataIds
        e.sourceCardID = cardIds
        action.event = e
        pb.action.append(action)
    }

    /// A template "Form" with a root card (1) holding `fields`, a tally and a
    /// flag.
    private func template(tabs: Bool = false, _ fields: [Ams_Protos_Template.TextField] = [],
                          _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Form"
        pb.externalID = "fst-root"
        pb.externalNumericID = 76
        pb.root = true
        pb.settings.showCardsAsTabs = tabs
        pb.formCards = [formCard(1, "Main", root: true, fields)]
        for (id, key) in [(Self.tallyId, "Tally"), (Self.flagId, "Flag")] {
            var meta = Ams_Protos_MetaData()
            meta.dataID = id
            meta.key = key
            pb.metaData.append(meta)
        }
        edit(&pb)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: ZinMessage(externalId: "m-1", numericTemplateId: 76, token: "", status: .newMessage))
        return template
    }

    private func tallyOf(_ template: AMSTemplate) -> String {
        template.metaWithId(Int(Self.tallyId))?.stringValue ?? ""
    }

    private func dataItem(_ id: Int32, string: String? = nil, list: [Int32]? = nil,
                          type: Ams_Protos_Data.Value.TypeEnum? = nil) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        var value = Ams_Protos_Data.Value()
        if let string {
            value.type = .string
            value.stringValue = string
        }
        if let list {
            value.type = .intArray
            value.intArrayValue = list
        }
        if let type { value.type = type }
        item.value = value
        return item
    }

    private func rule(_ comparison: Ams_Protos_Conditional.Rule.Comparison, _ item: Ams_Protos_Data.Item) -> Ams_Protos_Conditional.Rule {
        var r = Ams_Protos_Conditional.Rule()
        r.comparison = comparison
        r.dataItem = item
        return r
    }

    private func style(color: String? = nil, _ edit: (inout Ams_Protos_UIStyle) -> Void = { _ in }) -> Ams_Protos_UIStyle {
        var s = Ams_Protos_UIStyle()
        if let color { s.color = color }
        edit(&s)
        return s
    }

    /// A style chosen while the flag reads `value`.
    private func style(color: String, whenFlagIs value: String) -> Ams_Protos_UIStyle {
        style(color: color) { s in
            var cond = Ams_Protos_Conditional()
            cond.rule = [rule(.is, dataItem(Self.flagId, string: value))]
            s.condition = cond
        }
    }

    private func render(_ template: AMSTemplate) throws {
        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: template.messageEditable, zinData: nil)
    }

    // MARK: - Cards as tabs (#43, #187, #222)

    /// The tab bar lists displayable cards that are showing, in card order;
    /// an embeddable list card never has a tab.
    func testTabsAreTheVisibleDisplayableCards() throws {
        let template = try template(tabs: true) { pb in
            var hidden = self.formCard(2, "Hidden")
            hidden.visibility = self.shownWhileFlag(is: "show")
            pb.formCards.append(hidden)
            pb.listCards = [self.listCard(3, "Embedded", embeddable: true), self.listCard(4, "Rows", embeddable: false)]
        }
        XCTAssertEqual(template.displayableCards.map(\.cardId), [1, 2, 4])
        XCTAssertEqual(template.tabCards().map(\.cardId), [1, 4])
        template.metaWithId(Int(Self.flagId))?.stringValue = "show"
        XCTAssertEqual(template.tabCards().map(\.cardId), [1, 2, 4])
    }

    /// A tab is titled by its card's title template rendered against the
    /// form's data as it stands, and by the card's name when it has none or
    /// renders blank.
    func testTabTitlesRenderTitleTemplatesAndFallBackToTheName() throws {
        let template = try template(tabs: true, [textField(501, "JobNo")]) { pb in
            var job = Ams_Protos_Template.SummaryTemplate.Part()
            job.type = .string
            job.order = 1
            job.stringPart = "Job "
            var jobNo = Ams_Protos_Template.SummaryTemplate.Part()
            jobNo.type = .data
            jobNo.order = 2
            jobNo.dataID = 501
            pb.formCards[0].titleTemplate.part = [job, jobNo]
            var blank = self.formCard(2, "Second")
            var missing = Ams_Protos_Template.SummaryTemplate.Part()
            missing.type = .data
            missing.order = 1
            missing.dataID = 502
            blank.titleTemplate.part = [missing]
            pb.formCards += [blank, self.formCard(3, "Third")]
        }
        let jobNo = try XCTUnwrap(template.fieldWithDataId(501) as? AMSTextField)
        jobNo.stringValue = "42"
        XCTAssertEqual(template.tabTitles(of: template.tabCards(), zinData: nil), ["Job 42", "Second", "Third"])

        jobNo.stringValue = "43"
        XCTAssertEqual(template.tabTitles(of: template.tabCards(), zinData: nil).first, "Job 43")
    }

    /// With tabs a link selects a tab: a hidden card, an embeddable one, a
    /// missing one and the card showing are no move.
    func testALinkWithTabsReachesOnlyACardWithATab() throws {
        let template = try template(tabs: true) { pb in
            var hidden = self.formCard(2, "Hidden")
            hidden.visibility = self.shownWhileFlag(is: "show")
            pb.formCards += [hidden, self.formCard(5, "Open")]
            pb.listCards = [self.listCard(3, "Embedded", embeddable: true)]
        }
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 5, showing: 1, in: template), .move(5))
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 2, showing: 1, in: template), .stay)
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 3, showing: 1, in: template), .stay)
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 99, showing: 1, in: template), .stay)
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 1, showing: 1, in: template), .stay)
        template.metaWithId(Int(Self.flagId))?.stringValue = "show"
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 2, showing: 1, in: template), .move(2))
    }

    /// Without tabs a link moves to any card of the form, hidden or
    /// embeddable; the card showing, or one the form lacks, is built again.
    func testALinkWithoutTabsReachesAnyCard() throws {
        let template = try template(tabs: false) { pb in
            var hidden = self.formCard(2, "Hidden")
            hidden.visibility = self.shownWhileFlag(is: "show")
            pb.formCards.append(hidden)
            pb.listCards = [self.listCard(3, "Embedded", embeddable: true)]
        }
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 2, showing: 1, in: template), .move(2))
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 3, showing: 1, in: template), .move(3))
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 1, showing: 1, in: template), .rebuild)
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 99, showing: 1, in: template), .rebuild)
    }

    /// A list card's tab is its name, title template or not: Android reads
    /// `titleTemplate` for form cards only (AMSIO.java:134-136).
    func testAListCardsTabIsItsNameWhateverItsTitleTemplate() throws {
        let template = try template(tabs: true) { pb in
            var part = Ams_Protos_Template.SummaryTemplate.Part()
            part.type = .string
            part.order = 1
            part.stringPart = "Rendered"
            var rows = self.listCard(4, "Rows", embeddable: false)
            rows.titleTemplate.part = [part]
            pb.listCards = [rows]
            pb.formCards[0].titleTemplate.part = [part]
        }
        XCTAssertEqual(template.tabTitles(of: template.tabCards(), zinData: nil), ["Rendered", "Rows"])
    }

    /// A change that hides every tab leaves the last tabs up, and a link
    /// still selects among them; once a card shows again the bar follows it.
    func testTabsHiddenAllAtOnceStayAsTheyWere() throws {
        let template = try template(tabs: true) { pb in
            pb.formCards[0].visibility = self.shownWhileFlag(is: "show")
            var second = self.formCard(2, "Second")
            second.visibility = self.shownWhileFlag(is: "show")
            pb.formCards.append(second)
        }
        let flag = try XCTUnwrap(template.metaWithId(Int(Self.flagId)))
        XCTAssertEqual(ZinCardNavigation.tabIds(in: template, held: []), [], "none showing at first: no tabs")

        flag.stringValue = "show"
        let held = ZinCardNavigation.tabIds(in: template, held: [])
        XCTAssertEqual(held, [1, 2])

        flag.stringValue = "hide"
        let tabs = ZinCardNavigation.tabIds(in: template, held: held)
        XCTAssertEqual(tabs, [1, 2])
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 2, showing: 1, in: template, tabs: tabs), .move(2))
        XCTAssertEqual(ZinCardNavigation.linkMove(to: 2, showing: 1, in: template), .stay, "without the held tabs")
    }

    // MARK: - TAB_NAVIGATION (#10, #189)

    /// Only a tab change in a template with tabs runs TAB_NAVIGATION.
    func testOnlyATabChangeRaisesTabNavigation() throws {
        let tabs = try template(tabs: true)
        let plain = try template(tabs: false)
        XCTAssertTrue(ZinCardNavigation.raisesTabNavigation(in: tabs, programmatic: false))
        XCTAssertFalse(ZinCardNavigation.raisesTabNavigation(in: tabs, programmatic: true))
        XCTAssertFalse(ZinCardNavigation.raisesTabNavigation(in: plain, programmatic: false))
    }

    /// Opening a message on its root card, with tabs or without, and opening
    /// an entry's form run no TAB_NAVIGATION: Android's first render is an
    /// initial TabSelectedEvent, and an entry's opening raises only
    /// CardChangedEvent.
    func testOpeningAFormRunsNoTabNavigation() throws {
        for tabs in [true, false] {
            for asEntry in [false, true] {
                let template = try template(tabs: tabs) { pb in
                    self.tally(&pb, "T", on: .navigation, cardIds: [1])
                }
                let zinData = ZinData()
                let window = try host(zinData: zinData)
                zinData.path.append(Route.templatesDetail(template, asEntry ? nil : ZinMessage(
                    externalId: UUID().uuidString, numericTemplateId: 76, token: "t", status: .newMessage)))
                RunLoop.main.run(until: Date().addingTimeInterval(1))
                XCTAssertTrue(template.isLive(cardId: 1), "tabs \(tabs), entry \(asEntry): the root card was built")
                XCTAssertEqual(tallyOf(template), "", "tabs \(tabs), entry \(asEntry)")
                close(window)
            }
        }
    }

    private func host(zinData: ZinData) throws -> UIWindow {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: TabsFormHost(zinData: zinData)
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        return window
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    // MARK: - Field sets (#159, #221)

    func testLayoutHorizontalIsReadAndDefaultsToFalse() throws {
        let template = try template { pb in
            var across = Ams_Protos_Template.FieldSet()
            across.externalID = 1
            across.layoutHorizontal = true
            var down = Ams_Protos_Template.FieldSet()
            down.externalID = 2
            pb.formCards[0].fieldSet = [across, down]
        }
        let card = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        XCTAssertEqual(card.fieldSets?.map(\.layoutHorizontal), [true, false])
    }

    /// Consecutive fields of one set share a run; a field with no set, with
    /// another set, or with a set the card doesn't declare closes it.
    func testFieldRunsGroupConsecutiveFieldsOfOneSet() throws {
        let fields = [
            textField(11, "A", order: 1, fieldSet: 1), textField(12, "B", order: 2, fieldSet: 1),
            textField(13, "C", order: 3),
            textField(14, "D", order: 4, fieldSet: 1),
            textField(15, "E", order: 5, fieldSet: 2), textField(16, "F", order: 6, fieldSet: 2),
            textField(17, "G", order: 7, fieldSet: 99),
        ]
        let template = try template(fields) { pb in
            var across = Ams_Protos_Template.FieldSet()
            across.externalID = 1
            across.layoutHorizontal = true
            var down = Ams_Protos_Template.FieldSet()
            down.externalID = 2
            pb.formCards[0].fieldSet = [across, down]
        }
        let runs = try XCTUnwrap(template.rootCard() as? AMSFormCard).fieldRuns()
        XCTAssertEqual(runs.map { $0.fields.map(\.label) }, [["A", "B"], ["C"], ["D"], ["E", "F"], ["G"]])
        XCTAssertEqual(runs.map { $0.fieldSet?.fieldSetId }, [1, nil, 1, 2, nil])
        XCTAssertEqual(runs.map(\.isHorizontal), [true, false, true, false, false])
    }

    /// Runs are told apart by instance, as the fields were: two fields the
    /// template gives one externalId still make two runs.
    func testRunsOfFieldsSharingAnIdStayDistinct() throws {
        let template = try template { pb in
            var first = Ams_Protos_Template.SeparatorField()
            first.label = "One"
            first.externalID = 7
            first.order = 1
            var second = Ams_Protos_Template.SeparatorField()
            second.label = "Two"
            second.externalID = 7
            second.order = 2
            pb.formCards[0].separatorFields = [first, second]
        }
        let runs = try XCTUnwrap(template.rootCard() as? AMSFormCard).fieldRuns()
        XCTAssertEqual(runs.map { $0.fields.map(\.fieldId) }, [[7], [7]])
        XCTAssertEqual(Set(runs.map(\.id)).count, 2)
    }

    // MARK: - Order ties (#85, #236, #53)

    /// Fields of equal order come out as Android reads them: text, range,
    /// date, choice group, list, separator, media, embedded card, button.
    func testFieldsOfEqualOrderKeepAndroidsSequence() throws {
        let template = try template([textField(20, "Text"), textField(21, "Early", order: -1)]) { pb in
            var button = Ams_Protos_Template.ButtonField()
            button.label = "Button"
            button.externalID = 29
            var embedded = Ams_Protos_Template.EmbeddedListCardField()
            embedded.label = "Embedded"
            embedded.externalID = 28
            embedded.dataID = 28
            embedded.listCardID = 3
            var media = Ams_Protos_Template.MediaField()
            media.label = "Media"
            media.externalID = 27
            media.dataID = 27
            var separator = Ams_Protos_Template.SeparatorField()
            separator.label = "Separator"
            separator.externalID = 26
            var list = Ams_Protos_Template.ListField()
            list.label = "List"
            list.externalID = 25
            list.dataID = 25
            list.numericListID = 5
            var choice = Ams_Protos_Template.ChoiceGroupField()
            choice.label = "Choice"
            choice.externalID = 24
            choice.dataID = 24
            choice.choices = ["A"]
            var date = Ams_Protos_Template.DateField()
            date.label = "Date"
            date.externalID = 23
            date.dataID = 23
            var range = Ams_Protos_Template.RangeField()
            range.label = "Range"
            range.externalID = 22
            range.dataID = 22
            pb.formCards[0].buttonFields = [button]
            pb.formCards[0].embeddedListCardFields = [embedded]
            pb.formCards[0].mediaFields = [media]
            pb.formCards[0].separatorFields = [separator]
            pb.formCards[0].listFields = [list]
            pb.formCards[0].choiceGroupFields = [choice]
            pb.formCards[0].dateFields = [date]
            pb.formCards[0].rangeFields = [range]
        }
        let card = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        XCTAssertEqual(card.fields.map(\.label),
                       ["Early", "Text", "Range", "Date", "Choice", "List", "Separator", "Media", "Embedded", "Button"])
    }

    /// Commands of equal order: call, location, remote load, set value,
    /// link, action — on a form card and on a list card.
    func testCommandsOfEqualOrderKeepAndroidsSequence() throws {
        var link = Ams_Protos_Template.LinkCommand()
        link.label = "Link"
        link.type = .card
        link.cardID = 1
        var remote = Ams_Protos_Template.RemoteLoadCommand()
        remote.label = "Remote"
        remote.dataID = 1
        var call = Ams_Protos_Template.CallCommand()
        call.label = "Call"
        call.dataID = 1
        var set = Ams_Protos_Template.SetValueCommand()
        set.label = "Set"
        set.dataID = 1
        set.value = "v"
        var location = Ams_Protos_Template.LocationCommand()
        location.label = "Location"
        location.targetMetaDataID = 1
        var action = Ams_Protos_Template.ActionCommand()
        action.label = "Action"
        action.actions = [.triggerEvent]
        var first = Ams_Protos_Template.ActionCommand()
        first.label = "First"
        first.actions = [.triggerEvent]
        first.order = -1

        let template = try template { pb in
            pb.formCards[0].linkCommands = [link]
            pb.formCards[0].remoteLoadCommands = [remote]
            pb.formCards[0].callCommands = [call]
            pb.formCards[0].setValueCommands = [set]
            pb.formCards[0].locationCommands = [location]
            pb.formCards[0].actionCommands = [action, first]
            var rows = self.listCard(4, "Rows", embeddable: false)
            rows.linkCommands = [link]
            rows.remoteLoadCommands = [remote]
            rows.callCommands = [call]
            rows.setValueCommands = [set]
            rows.locationCommands = [location]
            rows.actionCommands = [action, first]
            pb.listCards = [rows]
        }
        let expected = ["First", "Call", "Location", "Remote", "Set", "Link", "Action"]
        XCTAssertEqual(template.rootCard()?.commands.map(\.label), expected)
        XCTAssertEqual(template.cardWithId(4)?.commands.map(\.label), expected)
    }

    /// The tie-break is the read position, whatever the sort does with
    /// equal keys.
    func testTheOrderSortIsStable() {
        let items = (0..<200).map { (order: $0 % 3, index: $0) }
        let sorted = TranssendSwiftProtoIO.stableSortedByOrder(items) { $0.order }
        XCTAssertEqual(sorted.map(\.index), items.sorted { ($0.order, $0.index) < ($1.order, $1.index) }.map(\.index))
    }

    // MARK: - Text styles: parsing (#72, #199, #228)

    /// Every UIStyle field, as UIStyle.fromProtoUiStyle reads it.
    func testATextStyleIsReadWhole() throws {
        let template = try template([textField(30, "Styled", type: .string)]) { pb in
            pb.formCards[0].textFields[0].uiStyle = self.style(color: "#ff0000") { s in
                s.alignment = .right
                s.size = 18
                s.style = .bold
                s.family = "serif"
                s.shadowColor = "#000000"
                s.shadowRadius = 2
                s.shadowDx = 1
                s.shadowDy = 3
                s.backgroundColor = ["#00ff00", "#0000ff"]
                s.backgroundRadius = 40
                s.backgroundStrokeWidth = 2
                s.backgroundStrokeColor = "navy"
                s.padding = 6
            }
        }
        let field = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let style = try XCTUnwrap(field.uiStyle)
        XCTAssertEqual(style.color, "#ff0000")
        XCTAssertEqual(style.alignment, .right)
        XCTAssertEqual(style.size, 18)
        XCTAssertEqual(style.textStyle, .bold)
        XCTAssertEqual(style.family, "serif")
        XCTAssertEqual(style.shadowColor, "#000000")
        XCTAssertEqual([style.shadowRadius, style.shadowDx, style.shadowDy], [2, 1, 3])
        XCTAssertEqual(style.backgroundColor, "#00ff00", "the first background colour")
        XCTAssertEqual(style.backgroundRadius, 40)
        XCTAssertEqual(style.backgroundStrokeWidth, 2)
        XCTAssertEqual(style.backgroundStrokeColor, "navy")
        XCTAssertEqual(style.padding, 6)
        XCTAssertNil(style.condition)
        XCTAssertTrue(field.conditionalUiStyles.isEmpty)
    }

    /// Unset: no colour, no alignment (centred when applied), NORMAL, no
    /// shadow, no background.
    func testAnEmptyStyleReadsAsAndroidsDefaults() throws {
        let template = try template([textField(30, "Styled", type: .string)]) { pb in
            pb.formCards[0].textFields[0].uiStyle = Ams_Protos_UIStyle()
        }
        let style = try XCTUnwrap((template.fieldWithDataId(30) as? AMSTextField)?.uiStyle)
        XCTAssertNil(style.color)
        XCTAssertNil(style.alignment)
        XCTAssertEqual(style.textStyle, .normal)
        XCTAssertEqual(style.shadowColor, "")
        XCTAssertNil(style.backgroundColor)
        let shown = AMSTextAppearance().applying(style)
        XCTAssertEqual(shown.alignment, .center)
        XCTAssertNil(shown.shadow)
        XCTAssertNil(shown.background)
    }

    /// Only IS, IS_NOT and HAS_VALUE rules with a comparison and a data item
    /// holding a non-blank STRING or a non-empty INT_ARRAY are kept; an unset
    /// grouping is OR.
    func testAConditionKeepsOnlyTheRulesAndroidEvaluates() {
        var cond = Ams_Protos_Conditional()
        var noComparison = Ams_Protos_Conditional.Rule()
        noComparison.dataItem = dataItem(1, string: "x")
        var noItem = Ams_Protos_Conditional.Rule()
        noItem.comparison = .is
        cond.rule = [
            rule(.is, dataItem(1, string: "x")),
            rule(.isNot, dataItem(2, list: [0, 2])),
            rule(.hasValue, dataItem(3, string: "any")),
            rule(.contains, dataItem(4, string: "x")),
            rule(.is, dataItem(5, string: "  ")),
            rule(.is, dataItem(6, list: [])),
            rule(.is, dataItem(7, type: .int)),
            noComparison,
            noItem,
        ]
        let read = TranssendSwiftProtoIO.readStyleCondition(fromProto: cond)
        XCTAssertEqual(read.grouping, .or)
        XCTAssertEqual(read.rules, [
            .init(comparison: .is, dataId: 1, value: .string("x")),
            .init(comparison: .isNot, dataId: 2, value: .list([0, 2])),
            .init(comparison: .hasValue, dataId: 3, value: .string("any")),
        ])
        cond.grouping = .and
        XCTAssertEqual(TranssendSwiftProtoIO.readStyleCondition(fromProto: cond).grouping, .and)
    }

    // MARK: - Text styles: evaluation

    /// A rule on nothing is false whatever it compares; IS compares type and
    /// value; HAS_VALUE takes any value, "" included.
    func testRulesJudgeTheDataAsAndroidsEvalRuleDoes() throws {
        let template = try template([textField(40, "Text")])
        let text = try XCTUnwrap(template.fieldWithDataId(40) as? AMSTextField)
        typealias Rule = AMSStyleCondition.Rule
        let isA = Rule(comparison: .is, dataId: 40, value: .string("a"))
        let isNotA = Rule(comparison: .isNot, dataId: 40, value: .string("a"))
        let has = Rule(comparison: .hasValue, dataId: 40, value: .string("x"))
        let isList = Rule(comparison: .is, dataId: 40, value: .list([0]))

        XCTAssertFalse(isA.holds(in: template))
        XCTAssertFalse(isNotA.holds(in: template), "no value: IS_NOT is false too")
        XCTAssertFalse(has.holds(in: template))

        text.stringValue = ""
        XCTAssertTrue(has.holds(in: template))
        XCTAssertTrue(isNotA.holds(in: template))

        text.stringValue = "a"
        XCTAssertTrue(isA.holds(in: template))
        XCTAssertFalse(isList.holds(in: template), "a STRING is never an INT_LIST")
        XCTAssertTrue(Rule(comparison: .isNot, dataId: 40, value: .list([0])).holds(in: template))
        XCTAssertFalse(Rule(comparison: .is, dataId: 40, value: .string("A")).holds(in: template))

        let and = AMSStyleCondition(grouping: .and, rules: [isA, has])
        let or = AMSStyleCondition(grouping: .or, rules: [isNotA, has])
        XCTAssertTrue(and.holds(in: template))
        XCTAssertTrue(or.holds(in: template))
        XCTAssertTrue(AMSStyleCondition(grouping: .and, rules: []).holds(in: template))
        XCTAssertFalse(AMSStyleCondition(grouping: .or, rules: []).holds(in: template))
    }

    /// With conditional styles the first that holds is chosen and none
    /// holding is no style, the base one never standing in; without them the
    /// base style is.
    func testTheFirstHoldingConditionalStyleIsChosenAndNeverTheBase() throws {
        let template = try template([textField(30, "Styled", type: .string), textField(31, "Plain", type: .string)]) { pb in
            pb.formCards[0].textFields[0].uiStyle = self.style(color: "#111111")
            pb.formCards[0].textFields[0].conditionalUiStyle = [
                self.style(color: "#222222", whenFlagIs: "a"),
                self.style(color: "#333333"),                       // no condition: never chosen
                self.style(color: "#444444", whenFlagIs: "a"),
            ]
            pb.formCards[0].textFields[1].uiStyle = self.style(color: "#555555")
        }
        let styled = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let plain = try XCTUnwrap(template.fieldWithDataId(31) as? AMSTextField)
        XCTAssertNil(styled.selectedStyle(in: template))
        template.metaWithId(Int(Self.flagId))?.stringValue = "a"
        XCTAssertEqual(styled.selectedStyle(in: template)?.color, "#222222")
        XCTAssertEqual(plain.selectedStyle(in: template)?.color, "#555555")
    }

    /// Each application sets alignment, text style and padding, and the
    /// colour, size, shadow and background only when the style has one.
    func testApplyingAStyleKeepsWhatItDoesNotSet() {
        func style(color: String? = nil, size: Float = 0, bold: Bool = false, shadow: String = "", radius: Float = 0,
                   background: String? = nil, padding: Float = 0) -> AMSTextStyle {
            AMSTextStyle(color: color, alignment: nil, size: size, textStyle: bold ? .bold : .normal, family: nil,
                         shadowColor: shadow, shadowRadius: radius, shadowDx: 1, shadowDy: 1,
                         backgroundColor: background, backgroundRadius: 30.7, backgroundStrokeWidth: 1,
                         backgroundStrokeColor: "", padding: padding, condition: nil)
        }
        let first = AMSTextAppearance().applying(style(color: "red", size: 20, bold: true, shadow: "#000000", radius: 2,
                                                       background: "#00ff00", padding: 4.9))
        XCTAssertEqual(first.background?.diameter, 30, "whole dp")
        XCTAssertNil(first.background?.strokeColor, "an empty stroke colour strokes nothing")
        XCTAssertEqual(first.padding, 4, "whole pixels")

        let second = first.applying(style())
        XCTAssertEqual(second.color, "red")
        XCTAssertEqual(second.size, 20)
        XCTAssertEqual(second.textStyle, .normal)
        XCTAssertNotNil(second.shadow)
        XCTAssertEqual(second.background, first.background)
        XCTAssertEqual(second.padding, 0)
        XCTAssertEqual(second.alignment, .center)

        let third = second.applying(style(color: "blue", shadow: "#000000", radius: 0))
        XCTAssertEqual(third.color, "blue")
        XCTAssertNil(third.shadow, "a 0 radius removes the shadow")
    }

    // MARK: - Text styles: when the view looks

    /// Built as text, the style chosen as the card builds applies, in the
    /// styled container. An input never styles.
    func testABuiltReadOnlyFieldTakesItsStyleAndAnInputDoesNot() throws {
        let template = try template([textField(30, "Shown", type: .string), textField(31, "Input")]) { pb in
            pb.formCards[0].textFields[0].uiStyle = self.style(color: "#123456")
            pb.formCards[0].textFields[1].uiStyle = self.style(color: "#123456")
        }
        let shown = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let input = try XCTUnwrap(template.fieldWithDataId(31) as? AMSTextField)
        XCTAssertNil(shown.shownStyle, "nothing before the card builds")
        try render(template)
        XCTAssertEqual(shown.shownStyle?.color, "#123456")
        XCTAssertTrue(shown.styleContained)
        XCTAssertNil(input.shownStyle)
        XCTAssertFalse(input.styleContained)
    }

    /// A style that applied as the view was built is chosen again when a
    /// rule's data changes; a later change matching nothing keeps it.
    func testAStyleThatAppliedFollowsItsRulesAndKeepsTheLastOne() throws {
        let template = try template([textField(30, "Styled", type: .string)]) { pb in
            pb.formCards[0].textFields[0].conditionalUiStyle = [
                self.style(color: "#aa0000", whenFlagIs: "a"),
                self.style(color: "#00bb00", whenFlagIs: "b"),
            ]
        }
        let field = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let flag = try XCTUnwrap(template.metaWithId(Int(Self.flagId)))
        flag.stringValue = "a"
        try render(template)
        XCTAssertEqual(field.shownStyle?.color, "#aa0000")

        flag.stringValue = "b"
        template.reconcileVisibility()
        XCTAssertEqual(field.shownStyle?.color, "#00bb00")

        flag.stringValue = "neither"
        template.reconcileVisibility()
        XCTAssertEqual(field.shownStyle?.color, "#00bb00", "the last style stays")
        XCTAssertTrue(field.styleContained)
    }

    /// No style at build: no rule observer, so a rule's data changing
    /// changes nothing; a change to the field's own value still looks again
    /// (the text change listener), and styles it outside the container.
    func testWithoutAStyleAtBuildOnlyTheFieldsOwnValueRestyles() throws {
        let template = try template([textField(30, "Styled", type: .string)]) { pb in
            pb.formCards[0].textFields[0].conditionalUiStyle = [self.style(color: "#aa0000", whenFlagIs: "a")]
        }
        let field = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let flag = try XCTUnwrap(template.metaWithId(Int(Self.flagId)))
        try render(template)
        XCTAssertNil(field.shownStyle)

        flag.stringValue = "a"
        template.reconcileVisibility()
        XCTAssertNil(field.shownStyle, "no observer was installed")

        field.stringValue = "written by JS"
        template.reconcileVisibility()
        XCTAssertEqual(field.shownStyle?.color, "#aa0000")
        XCTAssertFalse(field.styleContained, "the container is decided as the view is built")
    }

    /// The inline editor installs its rule observer whatever the first bind
    /// chose, and each bind puts the text in the container only when a
    /// style is chosen.
    func testAnInlineEntryFollowsItsRulesFromTheFirstBind() throws {
        let template = try template([textField(30, "Styled", type: .string)]) { pb in
            pb.formCards[0].textFields[0].conditionalUiStyle = [self.style(color: "#aa0000", whenFlagIs: "a")]
        }
        let field = try XCTUnwrap(template.fieldWithDataId(30) as? AMSTextField)
        let flag = try XCTUnwrap(template.metaWithId(Int(Self.flagId)))
        template.onInlineEntryBound(editable: true, zinData: nil)
        XCTAssertNil(field.shownStyle)

        flag.stringValue = "a"
        template.reconcileVisibility()
        XCTAssertEqual(field.shownStyle?.color, "#aa0000")

        template.onInlineEntryBound(editable: true, zinData: nil)
        XCTAssertTrue(field.styleContained)
        flag.stringValue = "b"
        template.onInlineEntryBound(editable: true, zinData: nil)
        XCTAssertFalse(field.styleContained)
        XCTAssertEqual(field.shownStyle?.color, "#aa0000", "the view keeps what it showed")
    }

    /// An input shown as text because the message isn't editable styles too.
    func testAnInputOnAReadOnlyMessageStyles() throws {
        let template = try template([textField(31, "Input")]) { pb in
            pb.formCards[0].textFields[0].uiStyle = self.style(color: "#123456")
        }
        let input = try XCTUnwrap(template.fieldWithDataId(31) as? AMSTextField)
        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: false, zinData: nil)
        XCTAssertEqual(input.shownStyle?.color, "#123456")
    }

    /// Android's colour grammar: #RRGGBB, #AARRGGBB and its names; anything
    /// else, which Android throws on, is no colour.
    func testColoursAreReadAsAndroidParsesThem() {
        XCTAssertNotNil(ZinColors.android("#ff0000"))
        XCTAssertNotNil(ZinColors.android("#80ff0000"))
        XCTAssertNotNil(ZinColors.android("Navy"))
        XCTAssertNil(ZinColors.android("ff0000"))
        XCTAssertNil(ZinColors.android("#ff00"))
        XCTAssertNil(ZinColors.android("#gg0000"))
        XCTAssertNil(ZinColors.android("chartreuse"))
        XCTAssertNil(ZinColors.android(""))
        XCTAssertNil(ZinColors.android(nil))
    }
}

private struct TabsFormHost: View {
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
