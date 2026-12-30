//
//  ListFieldIdentityTests.swift
//  TranssendTests
//
//  A list field as Android holds it: the selected row's id alone, typed as
//  its list types ids, put by every path that writes data — default data,
//  restore-default, a remote record, JS — and resolved against the device's
//  list whenever it is shown (AMSUIListField.kt:143-166). An id with no row
//  is shown as 'Item Missing From List.' and still sent.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ListFieldIdentityTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let jobListId: Int64 = 70     // INT ids
    private static let zoneListId: Int64 = 71    // STRING ids
    private static let jobId: Int32 = 9700
    private static let zoneId: Int32 = 9701
    private static let probeId: Int32 = 9790

    private var containers: [ModelContainer] = []

    private func column(_ id: Int32, _ key: String, string: String? = nil, int: Int32? = nil) -> MessageItem {
        MessageItem(id: id, key: key, type: int == nil ? .STRING : .INT, stringValue: string ?? "", stringArrayValue: [],
                    intValue: int ?? 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func jobRow(_ id: Int32, _ name: String) -> ListItem {
        var row = ListItem()
        row.items = [column(1, "JobID", int: id), column(2, "Name", string: name)]
        return row
    }

    private func zoneRow(_ code: String) -> ListItem {
        var row = ListItem()
        row.items = [column(1, "Code", string: code)]
        return row
    }

    /// A ZinData on its own in-memory store holding an INT-id job list
    /// (123 Alpha, 456 Beta) and a STRING-id zone list (Z-1, Z-2).
    private func store() throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let jobs = ZinList(externalId: "jobs", externalNumericId: Self.jobListId, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .INT, identityFieldId: 1, identityField: "JobID",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        jobs.listItems = [jobRow(123, "Alpha"), jobRow(456, "Beta")]
        let zones = ZinList(externalId: "zones", externalNumericId: Self.zoneListId, name: "Zones", noSelectionMessage: "",
                            template: nil, identityClassType: .STRING, identityFieldId: 1, identityField: "Code",
                            serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        zones.listItems = [zoneRow("Z-1"), zoneRow("Z-2")]
        context.insert(jobs)
        context.insert(zones)
        try context.save()
        let zinData = ZinData()
        zinData.modelContext = context
        return (zinData, context)
    }

    private func listField(_ id: Int32, _ label: String, list: Int64) -> Ams_Protos_Template.ListField {
        var f = Ams_Protos_Template.ListField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.numericListID = list
        return f
    }

    private func wireValue(_ id: Int32, _ fill: (inout Ams_Protos_Data.Value) -> Void) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        fill(&value)
        item.value = value
        return item
    }

    private func stringDefault(_ id: Int32, _ text: String) -> Ams_Protos_Data.Item {
        wireValue(id) { $0.type = .string; $0.stringValue = text }
    }

    /// The Yellow Card with a job and a zone list field on its root card, a
    /// "Probe" metadata entry JS can tally into, and whatever `edit` adds.
    private func template(defaults: [Ams_Protos_Data.Item] = [],
                          _ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].listFields.append(listField(Self.jobId, "LFJob", list: Self.jobListId))
        pb.formCards[root].listFields.append(listField(Self.zoneId, "LFZone", list: Self.zoneListId))
        var probe = Ams_Protos_MetaData()
        probe.dataID = Self.probeId
        probe.key = "Probe"
        pb.metaData.append(probe)
        if !defaults.isEmpty {
            var data = Ams_Protos_Data()
            data.items = defaults
            pb.messageDefaultData = data
        }
        edit(&pb, root)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func newMessage(for template: AMSTemplate) -> ZinMessage {
        ZinMessage(externalId: UUID().uuidString, numericTemplateId: template.templateId, token: "", status: .newMessage)
    }

    /// What ZinTemplateView.composeNew and the form's load do for a new message.
    private func compose(_ template: AMSTemplate, zinData: ZinData) -> ZinMessage {
        let message = newMessage(for: template)
        template.creation = .compose
        _ = template.load(message, zinData: zinData)
        return message
    }

    private func saved(_ template: AMSTemplate, zinData: ZinData) -> [MessageItem] {
        let message = newMessage(for: template)
        _ = message.saveItems(template: template, zinData: zinData)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    private func job(_ template: AMSTemplate) throws -> AMSListField {
        try XCTUnwrap(template.fieldWithDataId(Int(Self.jobId)) as? AMSListField)
    }

    private func zone(_ template: AMSTemplate) throws -> AMSListField {
        try XCTUnwrap(template.fieldWithDataId(Int(Self.zoneId)) as? AMSListField)
    }

    private func name(of field: AMSListField) -> String? {
        field.listItm?.items.first { $0.key == "Name" }?.stringValue
    }

    private func jsAction(_ fn: String, onValueOf dataId: Int32) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = [dataId]
        a.event = e
        return a
    }

    private func tallyScript(_ fn: String, _ letter: String) -> String {
        "\nfunction \(fn)(m) { return { data: { Probe: (m.Probe || '') + '\(letter)' } }; }"
    }

    // MARK: - Default data (#91, #161, #180)

    /// A new message's list-field default shows the row and posts its id as
    /// an INT. The default comes as a STRING, which Android's
    /// applyListFieldDefaults turns into the list's int id.
    func testNewMessageListFieldDefaultShowsTheRowAndPostsTheTypedId() throws {
        let (zinData, _) = try store()
        let template = try template(defaults: [stringDefault(Self.jobId, "123"), stringDefault(Self.zoneId, "Z-2")])
        _ = compose(template, zinData: zinData)

        let job = try job(template)
        XCTAssertEqual(name(of: job), "Alpha", "the default's row is shown")
        XCTAssertEqual(job.selectedIdentity, ListIdentity(value: "123", intValue: 123))
        XCTAssertNil(job.rawIdentity)
        XCTAssertEqual(try zone(template).listItm?.items.first?.stringValue, "Z-2")

        let out = saved(template, zinData: zinData)
        XCTAssertEqual(sent(Self.jobId, in: out)?.type, .INT)
        XCTAssertEqual(sent(Self.jobId, in: out)?.intValue, 123)
        XCTAssertEqual(sent(Self.zoneId, in: out)?.type, .STRING)
        XCTAssertEqual(sent(Self.zoneId, in: out)?.stringValue, "Z-2")

        // The remote-load payload carries the same typed ids.
        let data = template.remoteLoadPayload()
        XCTAssertEqual(data[Int(Self.jobId)] as? Int, 123)
        XCTAssertEqual(data[Int(Self.zoneId)] as? String, "Z-2")
    }

    /// Only a new message types a list-field default: a STRING that isn't a
    /// number is dropped there, while a reply and a new entry put it as it
    /// is, where it shows as missing and is still sent.
    func testNonNumericDefaultForAnIntListIsDroppedOnlyOnANewMessage() throws {
        let (zinData, _) = try store()
        let composed = try template(defaults: [stringDefault(Self.jobId, "abc")])
        _ = compose(composed, zinData: zinData)
        XCTAssertFalse(try job(composed).hasListValue)
        XCTAssertNil(sent(Self.jobId, in: saved(composed, zinData: zinData)))

        let reply = try template(defaults: [stringDefault(Self.jobId, "abc")])
        reply.creation = .reply
        _ = reply.load(newMessage(for: reply), zinData: zinData)
        XCTAssertEqual(try job(reply).rawIdentity, ListIdentity(value: "abc", intValue: nil))
        XCTAssertEqual(sent(Self.jobId, in: saved(reply, zinData: zinData))?.stringValue, "abc")

        let entry = try template(defaults: [stringDefault(Self.jobId, "abc")])
        entry.prepareAsNewEntry(of: nil, zinData: zinData)
        XCTAssertEqual(try job(entry).rawIdentity?.value, "abc")
    }

    /// An id the device's list has no row for: the field shows it missing,
    /// still posts it (with no row snapshot), and JS doesn't see it. Clear
    /// removes it.
    func testUnknownIdShowsAsMissingAndIsStillPosted() throws {
        let (zinData, _) = try store()
        let template = try template(defaults: [stringDefault(Self.jobId, "999")])
        _ = compose(template, zinData: zinData)

        let job = try job(template)
        XCTAssertNil(job.listItm)
        XCTAssertEqual(job.rawIdentity, ListIdentity(value: "999", intValue: 999),
                       "shown as 'Item Missing From List.'")
        XCTAssertTrue(job.hasValidValue(), "a required field holding an id is filled")

        let item = try XCTUnwrap(sent(Self.jobId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(item.type, .INT)
        XCTAssertEqual(item.intValue, 999)
        XCTAssertTrue(item.mapArrayValue.isEmpty)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: zinData)["LFJob"], "toJS omits an unresolved row")

        let before = job.valueToken
        job.clearSelection()
        XCTAssertNotEqual(job.valueToken, before, "clearing an id with no row is a value change")
        XCTAssertFalse(job.hasListValue)
        XCTAssertNil(sent(Self.jobId, in: saved(template, zinData: zinData)))
    }

    /// Default data keeps its type: metadata takes an INT, a DATE or an
    /// array as such, and a key nothing on the form owns is kept and sent.
    func testMetadataAndUnownedDefaultsKeepTheirType() throws {
        let (zinData, _) = try store()
        let when: Int64 = 1_700_000_000_123
        let template = try template(defaults: [
            wireValue(124) { $0.type = .int; $0.intValue = 42 },
            wireValue(125) { $0.type = .date; $0.longValue = when },
            wireValue(127) { $0.type = .intArray; $0.intArrayValue = [3, 4] },
            wireValue(122) { $0.type = .stringArray; $0.stringArrayValue = ["a", "b"] },
            wireValue(9795) { $0.type = .int; $0.intValue = 7 },
            stringDefault(9796, "loose"),
        ])
        template.applyDefaultData(zinData: zinData)

        XCTAssertEqual(template.metaWithId(124)?.valueType, .INT)
        XCTAssertEqual(template.metaWithId(124)?.stringValue, "42")
        XCTAssertEqual(template.metaWithId(125)?.valueType, .DATE)
        XCTAssertEqual(template.metaWithId(125)?.stringValue, String(when))

        let out = saved(template, zinData: zinData)
        XCTAssertEqual(sent(124, in: out)?.type, .INT)
        XCTAssertEqual(sent(124, in: out)?.intValue, 42)
        XCTAssertEqual(sent(125, in: out)?.type, .DATE)
        XCTAssertEqual(sent(125, in: out)?.longValue, when)
        XCTAssertEqual(sent(127, in: out)?.intArrayValue, [3, 4])
        XCTAssertEqual(sent(122, in: out)?.stringArrayValue, ["a", "b"])
        XCTAssertEqual(sent(9795, in: out)?.type, .INT)
        XCTAssertEqual(sent(9795, in: out)?.intValue, 7)
        XCTAssertEqual(sent(9796, in: out)?.stringValue, "loose")
    }

    // MARK: - Restore default and remote merge (#5)

    /// RESTORE_DEFAULT puts the list field's default back and raises its
    /// value change; a date given a STRING default holds it, as Android's
    /// data map does, and raises its change too.
    func testRestoreDefaultResetsAListFieldAndRaisesOnlyWhatItWrote() throws {
        let (zinData, _) = try store()
        let template = try template(defaults: [stringDefault(Self.jobId, "123"), stringDefault(9703, "not a date")]) { pb, root in
            var date = Ams_Protos_Template.DateField()
            date.label = "When"; date.externalLabel = "When"
            date.externalID = 9703; date.dataID = 9703; date.order = 1703
            date.dateType = .date
            pb.formCards[root].dateFields.append(date)
            pb.jsFunctions += self.tallyScript("tallyJob", "L") + self.tallyScript("tallyDate", "D")
            pb.action.append(self.jsAction("tallyJob", onValueOf: Self.jobId))
            pb.action.append(self.jsAction("tallyDate", onValueOf: 9703))
            for target in [Self.jobId, 9703] {
                var restore = Ams_Protos_Template.Action()
                restore.type = .restoreDefault
                restore.targetDataID = target
                var e = Ams_Protos_Template.Event()
                e.type = .named
                e.sourceEventName = "reset"
                restore.event = e
                pb.action.append(restore)
            }
        }
        let job = try job(template)
        job.assign(ListIdentity(value: "456", intValue: 456), zinData: zinData)
        XCTAssertEqual(name(of: job), "Beta")

        template.onJSnamed(eventName: "reset", zinData: zinData)

        XCTAssertEqual(name(of: job), "Alpha")
        XCTAssertEqual(job.selectedIdentity?.intValue, 123)
        // `data.put` whatever the type (EditMessageUtils.kt:692-699): the
        // date holds the STRING, shows no value, and its change is raised.
        let date = try XCTUnwrap(template.fieldWithDataId(9703) as? AMSDateField)
        XCTAssertFalse(date.hasValue)
        XCTAssertEqual(date.passthroughItem?.stringValue, "not a date")
        XCTAssertEqual(template.metaWithId(Int(Self.probeId))?.stringValue, "LD",
                       "both targets were put, so both value changes ran")
    }

    /// On a message being composed, RESTORE_DEFAULT reads the defaults
    /// `newMessage` typed, as Android's template holds them after
    /// applyListFieldDefaults: a non-numeric default for an INT-id list was
    /// dropped, so restoring it changes nothing and raises nothing. A draft
    /// reopened restores the default as it is.
    func testRestoreDefaultOnAComposedMessageUsesTheTypedDefaults() throws {
        let (zinData, _) = try store()
        func make() throws -> AMSTemplate {
            try template(defaults: [stringDefault(Self.jobId, "abc")]) { pb, _ in
                pb.jsFunctions += self.tallyScript("tallyJob", "L")
                pb.action.append(self.jsAction("tallyJob", onValueOf: Self.jobId))
                var restore = Ams_Protos_Template.Action()
                restore.type = .restoreDefault
                restore.targetDataID = Self.jobId
                var e = Ams_Protos_Template.Event()
                e.type = .named
                e.sourceEventName = "reset"
                restore.event = e
                pb.action.append(restore)
            }
        }
        let composed = try make()
        _ = compose(composed, zinData: zinData)
        let job = try job(composed)
        job.assign(ListIdentity(value: "456", intValue: 456), zinData: zinData)
        composed.onJSnamed(eventName: "reset", zinData: zinData)
        XCTAssertEqual(name(of: job), "Beta", "the dropped default restores nothing")
        XCTAssertEqual(composed.metaWithId(Int(Self.probeId))?.stringValue, "", "and raises nothing")

        let reopened = try make()
        let other = try self.job(reopened)
        other.assign(ListIdentity(value: "456", intValue: 456), zinData: zinData)
        reopened.onJSnamed(eventName: "reset", zinData: zinData)
        XCTAssertEqual(other.rawIdentity, ListIdentity(value: "abc", intValue: nil))
        XCTAssertEqual(reopened.metaWithId(Int(Self.probeId))?.stringValue, "L")
    }

    /// A remote record's value at a list field selects that row; one the list
    /// doesn't have is held as missing rather than leaving the old row.
    func testRemoteMergeSetsAListField() throws {
        let (zinData, _) = try store()
        let template = try template()
        let job = try job(template)
        job.assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)

        let record = TranssendDictionary()
        record[Int(Self.jobId)] = 456
        template.mergeRemoteData(record, zinData: zinData)
        XCTAssertEqual(name(of: job), "Beta")

        let unknown = TranssendDictionary()
        unknown[Int(Self.jobId)] = 777
        template.mergeRemoteData(unknown, zinData: zinData)
        XCTAssertNil(job.listItm, "the old row must not stay and be sent")
        XCTAssertEqual(job.rawIdentity?.intValue, 777)
    }

    // MARK: - Typed identity in rules and links (#93)

    /// HAS_VALUE counts only a STRING or an INT_LIST, so a list field holding
    /// an INT id has no value to a rule, and is neither IS nor CONTAINS
    /// anything (ValueVisibilityRule.java:62-120). A STRING id compares.
    func testIntIdentityReadsAsNoValueToARuleAndAStringOneCompares() throws {
        let (zinData, _) = try store()
        func rule(_ dataId: Int32, _ comparison: Ams_Protos_Template.VisibilityConfig.Rule.Comparison,
                  _ value: String? = nil) -> Ams_Protos_Template.VisibilityConfig {
            var r = Ams_Protos_Template.VisibilityConfig.Rule()
            r.type = .value
            r.comparison = comparison
            r.dataID = dataId
            if let value {
                r.valueType = .string
                r.stringValue = value
            }
            var vis = Ams_Protos_Template.VisibilityConfig()
            vis.action = .show
            vis.grouping = .and
            vis.rule = [r]
            return vis
        }
        func text(_ id: Int32, _ vis: Ams_Protos_Template.VisibilityConfig) -> Ams_Protos_Template.TextField {
            var f = Ams_Protos_Template.TextField()
            f.label = "T\(id)"; f.externalLabel = "T\(id)"
            f.externalID = id; f.dataID = id; f.order = 1000 + id
            f.type = .singleLine
            f.visibility = vis
            return f
        }
        let template = try template { pb, root in
            pb.formCards[root].textFields.append(text(9710, rule(Self.jobId, .hasValue)))
            pb.formCards[root].textFields.append(text(9711, rule(Self.jobId, .doesNotHaveValue)))
            pb.formCards[root].textFields.append(text(9712, rule(Self.jobId, .is, "123")))
            pb.formCards[root].textFields.append(text(9713, rule(Self.jobId, .isNot, "123")))
            pb.formCards[root].textFields.append(text(9714, rule(Self.zoneId, .hasValue)))
            pb.formCards[root].textFields.append(text(9715, rule(Self.zoneId, .is, "Z-1")))
        }
        func visible(_ id: Int) -> Bool { template.fieldWithDataId(id)?.getVisibility() ?? false }

        XCTAssertFalse(visible(9710), "nothing selected: no value")
        XCTAssertTrue(visible(9711))
        XCTAssertFalse(visible(9712), "no value is IS nothing")
        XCTAssertTrue(visible(9713))

        try job(template).assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        try zone(template).assign(ListIdentity(value: "Z-1", intValue: nil), zinData: zinData)
        guard case .other = ZinSetUp.ruleValue(at: Int(Self.jobId), temp: template) else {
            return XCTFail("an INT id is a value no rule compares")
        }
        XCTAssertFalse(visible(9710), "HAS_VALUE is false for an INT id")
        XCTAssertTrue(visible(9711))
        XCTAssertFalse(visible(9712))
        XCTAssertTrue(visible(9713))
        XCTAssertTrue(visible(9714), "a STRING id is a value")
        XCTAssertTrue(visible(9715), "and compares as the id, not the row's first column")
    }

    /// A conditional link compares a STRING id only; an INT id, or none, is
    /// neither equal nor not equal (AMSLinkCommandConditional.java:52-60).
    func testLinkConditionComparesOnlyAStringIdentity() throws {
        let (zinData, _) = try store()
        let template = try template()
        func met(_ dataId: Int32, _ op: LinkCommandConditionalOperation, _ value: String) -> Bool {
            ZinSetUp.linkConditionMet(AMSLinkCommandConditional(type: .card, operation: op, targetCardId: 1, targetTemplateId: nil,
                                                                targetDataId: nil, dataId: Int(dataId), value: value), temp: template,
                                      currentCard: template.rootCard())
        }
        XCTAssertFalse(met(Self.zoneId, .equal, "Z-1"))
        XCTAssertFalse(met(Self.zoneId, .not_equal, "Z-1"), "no value matches neither way")

        try job(template).assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        try zone(template).assign(ListIdentity(value: "Z-1", intValue: nil), zinData: zinData)
        XCTAssertFalse(met(Self.jobId, .equal, "123"))
        XCTAssertFalse(met(Self.jobId, .not_equal, "999"))
        XCTAssertTrue(met(Self.zoneId, .equal, "Z-1"))
        XCTAssertTrue(met(Self.zoneId, .not_equal, "Z-2"))
        XCTAssertFalse(met(Self.zoneId, .not_equal, "Z-1"))
    }

    // MARK: - JS assignment (#24)

    /// Android stores what JS returns for a list field without a lookup, in
    /// the list's own id type only. An unknown id replaces the old row and is
    /// sent; the wrong type changes nothing; an object gives its id column.
    func testJSAssignmentStoresTheIdAndNeverKeepsTheOldRow() throws {
        let (zinData, _) = try store()
        let template = try template { pb, _ in
            pb.jsFunctions += """

            function jobUnknown(m) { return { data: { LFJob: 999 } }; }
            function jobAsText(m) { return { data: { LFJob: '456' } }; }
            function jobFromRow(m) { return { data: { LFJob: { JobID: 456, Name: 'ignored' } } }; }
            function jobCopied(m) { return { data: { LFJob: m.LFJob.JobID + 0 } }; }
            function zoneAsNumber(m) { return { data: { LFZone: 7 } }; }
            function zoneUnknown(m) { return { data: { LFZone: 'Z-9' } }; }
            function jobCleared(m) { return { data: { LFJob: '' } }; }
            function zoneCleared(m) { return { data: { LFZone: '' } }; }
            """
        }
        let job = try job(template)
        let zone = try zone(template)
        func run(_ fn: String) { ZinJSON(template: template, zinData: zinData).trigger(funcName: fn) }

        job.assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        run("jobUnknown")
        XCTAssertNil(job.listItm, "the old row is not kept")
        XCTAssertEqual(job.rawIdentity, ListIdentity(value: "999", intValue: 999))
        XCTAssertEqual(sent(Self.jobId, in: saved(template, zinData: zinData))?.intValue, 999)

        run("jobAsText")
        XCTAssertEqual(job.rawIdentity?.intValue, 999, "a string is not an id of an INT-id list")

        run("jobFromRow")
        XCTAssertEqual(name(of: job), "Beta", "an object is read for its id column")

        job.assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        run("jobCopied")
        XCTAssertEqual(name(of: job), "Alpha", "a computed integral number is taken")

        zone.assign(ListIdentity(value: "Z-1", intValue: nil), zinData: zinData)
        run("zoneAsNumber")
        XCTAssertEqual(zone.listItm?.items.first?.stringValue, "Z-1", "a number is not an id of a STRING-id list")
        run("zoneUnknown")
        XCTAssertNil(zone.listItm)
        XCTAssertEqual(zone.rawIdentity, ListIdentity(value: "Z-9", intValue: nil))

        // '' is a string, which an INT-id list takes no id from: the row
        // stays (AMSJsAPI.java:271-272). A STRING-id list stores it, shows
        // it missing and posts it (:263-270).
        run("jobCleared")
        XCTAssertEqual(name(of: job), "Alpha", "'' is no id of an INT-id list")
        run("zoneCleared")
        XCTAssertNil(zone.listItm)
        XCTAssertEqual(zone.rawIdentity, ListIdentity(value: "", intValue: nil))
        XCTAssertTrue(zone.showsItemMissing)
        let posted = try XCTUnwrap(sent(Self.zoneId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(posted.type, .STRING)
        XCTAssertEqual(posted.stringValue, "")
    }

    // MARK: - Reopening a draft (#92, #296)

    /// A saved draft keeps the row it was picked with, but only its id is
    /// taken back: the row is found again in the list as it is now. A row
    /// since removed shows as missing and its id is still sent; with no list
    /// at all the saved row is what there is to show.
    func testDraftReopenResolvesTheRowAgainstTheCurrentList() throws {
        let (zinData, context) = try store()
        let first = try template()
        try job(first).assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        let draft = newMessage(for: first)
        _ = draft.saveItems(template: first, zinData: zinData)
        XCTAssertEqual(sent(Self.jobId, in: draft.items)?.mapArrayValue.count, 1, "the row goes into the draft")

        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        var rows = jobs.listItems
        rows[0].items[1].stringValue = "Alpha renamed"
        jobs.listItems = rows
        try context.save()

        let renamed = try template()
        renamed.repopulate(mssItems: draft.items, zinData: zinData)
        XCTAssertEqual(name(of: try job(renamed)), "Alpha renamed", "the row as the list has it now")

        jobs.listItems = [rows[1]]
        try context.save()
        let removed = try template()
        removed.repopulate(mssItems: draft.items, zinData: zinData)
        XCTAssertNil(try job(removed).listItm)
        XCTAssertEqual(try job(removed).rawIdentity, ListIdentity(value: "123", intValue: 123))
        let resent = try XCTUnwrap(sent(Self.jobId, in: saved(removed, zinData: zinData)))
        XCTAssertEqual(resent.type, .INT)
        XCTAssertEqual(resent.intValue, 123)

        context.delete(jobs)
        try context.save()
        let noList = try template()
        noList.repopulate(mssItems: draft.items, zinData: zinData)
        XCTAssertEqual(name(of: try job(noList)), "Alpha", "no list: the saved row")
        XCTAssertEqual(sent(Self.jobId, in: saved(noList, zinData: zinData))?.intValue, 123)
    }

    /// A downloaded message carries the id alone. With a row it resolves;
    /// without one it is kept and resent rather than dropped.
    func testReceivedIdWithNoRowIsKeptAndResent() throws {
        let (zinData, _) = try store()
        let template = try template()
        let items = [MessageItem(id: Self.jobId, key: "LFJob", type: .INT, stringValue: "", stringArrayValue: [], intValue: 555,
                                 intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])]
        template.repopulate(mssItems: items, zinData: zinData)
        XCTAssertEqual(try job(template).rawIdentity?.intValue, 555)
        XCTAssertEqual(sent(Self.jobId, in: saved(template, zinData: zinData))?.intValue, 555)
    }

    /// A value at a list field that is no id — an array, a DATE — finds no
    /// row in Android's typed lookup, shows as missing and goes back out as
    /// it came. Its digits (or a "0" for an array) must never be read as an
    /// id and sent in its place.
    func testValueThatIsNoIdIsHeldShownMissingAndResent() throws {
        let (zinData, _) = try store()
        let when: Int64 = 1_700_000_000_123
        let template = try template()
        let items = [
            MessageItem(id: Self.jobId, key: "LFJob", type: .INTARRAY, stringValue: "", stringArrayValue: [], intValue: 0,
                        intArrayValue: [3, 4], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: []),
            MessageItem(id: Self.zoneId, key: "LFZone", type: .DATE, stringValue: "", stringArrayValue: [], intValue: 0,
                        intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: when, mapArrayValue: []),
        ]
        template.repopulate(mssItems: items, zinData: zinData)
        let job = try job(template)
        let zone = try zone(template)

        for field in [job, zone] {
            XCTAssertNil(field.listItm)
            XCTAssertNil(field.rawIdentity, "not an id")
            XCTAssertTrue(field.showsItemMissing, "shown as 'Item Missing From List.'")
            XCTAssertTrue(field.hasListValue)
            XCTAssertTrue(field.hasValidValue())
        }
        let out = saved(template, zinData: zinData)
        XCTAssertEqual(sent(Self.jobId, in: out)?.type, .INTARRAY)
        XCTAssertEqual(sent(Self.jobId, in: out)?.intArrayValue, [3, 4])
        XCTAssertEqual(sent(Self.zoneId, in: out)?.type, .DATE)
        XCTAssertEqual(sent(Self.zoneId, in: out)?.longValue, when)
        let js = ZinJSON.msgData(for: template, zinData: zinData)
        XCTAssertNil(js["LFJob"], "toJS finds no row for it")
        XCTAssertNil(js["LFZone"])

        // Clearing it is a value change and removes it.
        let before = job.valueToken
        job.clearSelection()
        XCTAssertNotEqual(job.valueToken, before)
        XCTAssertFalse(job.showsItemMissing)
        XCTAssertFalse(job.hasListValue)
        XCTAssertNil(sent(Self.jobId, in: saved(template, zinData: zinData)))

        // Anything put there replaces it.
        zone.assign(ListIdentity(value: "Z-2", intValue: nil), zinData: zinData)
        XCTAssertFalse(zone.showsItemMissing)
        XCTAssertEqual(sent(Self.zoneId, in: saved(template, zinData: zinData))?.type, .STRING)
        XCTAssertEqual(sent(Self.zoneId, in: saved(template, zinData: zinData))?.stringValue, "Z-2")
    }

    /// A draft an older build saved carries the row's first column as its
    /// value, which isn't the id for a list whose identity column comes
    /// later. The saved row still has that column, so the id is read from
    /// it and the row is found.
    func testOldDraftWhoseValueIsTheFirstColumnResolvesByTheSavedRow() throws {
        let (zinData, context) = try store()
        let plantListId: Int64 = 72
        let plantId: Int32 = 9702
        let plants = ZinList(externalId: "plants", externalNumericId: plantListId, name: "Plants", noSelectionMessage: "",
                             template: nil, identityClassType: .INT, identityFieldId: 2, identityField: "PlantID",
                             serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        var crane = ListItem()
        crane.items = [column(1, "Name", string: "Crane"), column(2, "PlantID", int: 55)]
        plants.listItems = [crane]
        context.insert(plants)
        try context.save()
        let template = try template { pb, root in
            pb.formCards[root].listFields.append(self.listField(plantId, "LFPlant", list: plantListId))
        }
        let draft = MessageItem(id: plantId, key: "LFPlant", type: .STRING, stringValue: "Crane", stringArrayValue: [], intValue: 0,
                                intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0,
                                mapArrayValue: [MapArray(items: crane.items)])
        template.repopulate(mssItems: [draft], zinData: zinData)

        let plant = try XCTUnwrap(template.fieldWithDataId(Int(plantId)) as? AMSListField)
        XCTAssertEqual(plant.listItm?.items.first?.stringValue, "Crane")
        XCTAssertEqual(plant.selectedIdentity, ListIdentity(value: "55", intValue: 55))
        let item = try XCTUnwrap(sent(plantId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(item.type, .INT)
        XCTAssertEqual(item.intValue, 55)
    }
}
