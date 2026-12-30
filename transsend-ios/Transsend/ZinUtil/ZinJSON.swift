//
//  ZinJSON.swift
//  Transsend iOS
//
//  Created on 8/09/25.
//

import Foundation
import JavaScriptCore

/// The JavaScript bridge: builds `msgData` for a template function, runs it,
/// and writes the result back. Shapes follow Android's `AMSJsAPI` (Rhino):
///
/// - in:  what the data map holds and nothing more (`toJS` iterates it,
///        AMSJsAPI.java:381-497): STRING → string, INT/LONG → number, DATE →
///        `Date`, choice group → array of labels, list field → object of the
///        selected row's columns, list card → array of entry objects. An
///        absent value is no key at all, so `'x' in msgData` reads the same.
/// - out: `toJava` (AMSJsAPI.java:213-379) by each item's type: a text field
///        or any metadata takes only a string, a range only an integer, a date
///        only a `Date`, a choice group only an array of its labels; anything
///        else is skipped. `data` (or `merge` when `data` is null), `delete`
///        (array of labels → value removed), `valid` (missing ⇒ false) with
///        `errorMessage` read only when invalid. Where Rhino throws reading a
///        result, what it hadn't taken by then is lost, as it is there.
@MainActor
class ZinJSON {

    let jsContext: JSContext
    let template: AMSTemplate
    // Needed so JS output can set a list-field selection by identity id
    // (e.g. data['A2JobID'] = msgData.A1JobID.JobID). nil disables that one feature.
    let zinData: ZinData?
    /// The form showing when an event runs this scope, for the value changes
    /// an embedded table's rows raise when a result replaces them
    /// (`AMSTemplate.jsEventHandler`). Nil when unknown.
    weak var displayed: AMSTemplate?

    init(template: AMSTemplate, zinData: ZinData? = nil) {
        self.jsContext = JSContext()
        self.template = template
        self.zinData = zinData
        // Android catches and logs every script failure (processEvent's
        // try/catch); a throwing template function must not take the form down.
        let name = template.name
        self.jsContext.exceptionHandler = { _, exception in
            print("JS error in \(name): \(exception?.toString() ?? "unknown")")
        }
    }

    /// The only way into JavaScriptCore. `evaluateScript` takes `String!`, and
    /// nil segfaults inside `JSEvaluateScript` — that was 2.03's crash on
    /// Insert New for a child template with actions but no JS of its own.
    /// Blank is skipped too: there's nothing to run.
    @discardableResult
    private func evaluate(_ source: String?) -> Bool {
        guard let source, source.isNotBlank() else { return false }
        jsContext.evaluateScript(source)
        return true
    }

    /// The named global, only when it is a function. Rhino's
    /// `(Function) scope.get(name)` throws for anything else and Android
    /// swallows it, so a missing function is a no-op, not an error.
    private func function(named name: String) -> JSValue? {
        guard name.isNotBlank(),
              let value = jsContext.objectForKeyedSubscript(name), value.isObject,
              let object = JSValueToObject(jsContext.jsGlobalContextRef, value.jsValueRef, nil),
              JSObjectIsFunction(jsContext.jsGlobalContextRef, object) else { return nil }
        return value
    }

    // MARK: - Running

    /// Evaluate the script this template's functions run in — its scope
    /// root's combined script (`AMSTemplate.combinedJS`) — once, for every
    /// call a dispatch makes. Android builds one `AMSJsAPI` per event and runs
    /// each of its actions there, so globals one function sets are there for
    /// the next (EditMessageUtils.kt:756-761). False when there is no script.
    @discardableResult
    func loadScope() -> Bool {
        evaluate(template.combinedJS(zinData: zinData))
    }

    /// Call one function of the loaded scope and apply what it returns.
    /// Returns the dataIds it wrote, then those it deleted, as `callJS`
    /// collects them (EditMessageUtils.kt:589-606).
    @discardableResult
    func call(funcName: String) -> [Int] {
        guard let vFunction = function(named: funcName) else { return [] }
        return applyResult(read(vFunction.call(withArguments: [msgData()])))
    }

    /// One function on its own: `loadScope`, then `call`.
    @discardableResult
    func trigger(funcName: String) -> [Int] {
        guard loadScope() else { return [] }
        return call(funcName: funcName)
    }

    /// `performValidation(msgData)` from the template's validation script.
    /// Android's `JsResult.valid` defaults to false, so a result with no
    /// boolean `valid` is a failed validation, and `errorMessage` is only
    /// consulted when invalid.
    func validate() -> (Bool, String) {
        // Android runs validation only for a non-blank script; once it does,
        // a missing performValidation leaves `valid` false.
        guard evaluate(template.jsValidationFunction) else { return (true, "") }
        let result = read(function(named: "performValidation")?.call(withArguments: [msgData()]))
        return result.valid ? (true, "") : (false, result.errorMessage)
    }

    /// `performJsDone` (EditMessageUtils.kt:630-642): `performDone` in a scope
    /// of the done script alone, its result applied. Returns the dataIds it
    /// changed, which Android raises one "jsDone changes" value change for —
    /// the caller's to dispatch (`AMSTemplate.dispatchValueChanges`).
    @discardableResult
    func done() -> [Int] {
        guard evaluate(template.jsDoneFunction) else { return [] }
        return call(funcName: "performDone")
    }

    // MARK: - Reading a result (AMSJsAPI.runScript)

    /// What `runScript` takes from a function's return value
    /// (AMSJsAPI.java:86-141).
    private struct JsResult {
        /// The object `toJava` converts and `processJsResult` merges.
        var payload: JSValue?
        /// The labels whose values are removed.
        var deleteKeys: [String] = []
        var valid = false
        var errorMessage = ""
    }

    /// Read a result as `runScript` does, stopping wherever it throws: its
    /// catch (AMSJsAPI.java:139) keeps only what had been assigned by then.
    ///
    /// Anything but a plain object fails the `(NativeObject)` cast: nothing
    /// at all. `data` must be a plain object or null, and null falls back to
    /// `merge`, which must be one or null too; `undefined`, a number, a string
    /// or an array in either is `jsToJava`'s conversion error, which loses the
    /// whole result, `delete` and `valid` included, as does data `toJava`
    /// can't convert (`conversionThrows`). No `data` key merges nothing, not
    /// even `merge`, and still deletes. A `delete` that isn't an array, or
    /// whose strings are followed by something else, throws once the data is
    /// taken: that is kept and nothing is deleted. One that doesn't start with
    /// a string is read as no labels at all.
    private func read(_ res: JSValue?) -> JsResult {
        var result = JsResult()
        guard let res, ZinJSON.isPlainObject(res) else { return result }

        if ZinJSON.hasOwn(res, "data"), let data = res.forProperty("data") {
            var payload: JSValue?
            if data.isNull {
                if ZinJSON.hasOwn(res, "merge"), let merge = res.forProperty("merge"), !merge.isNull {
                    guard ZinJSON.isPlainObject(merge) else { return result }
                    payload = merge
                }
            } else {
                guard ZinJSON.isPlainObject(data) else { return result }
                payload = data
            }
            if let payload, ZinJSON.conversionThrows(payload, into: template, zinData: zinData) {
                return result
            }
            result.payload = payload
        }

        if ZinJSON.hasOwn(res, "delete"), let delete = res.forProperty("delete"), !delete.isNull {
            guard delete.isArray else { return result }
            let elements = ZinJSON.elements(of: delete)
            if let first = elements.first, first.isString {
                var keys: [String] = []
                for element in elements {
                    if element.isString {
                        keys.append(element.toString())
                    } else if !element.isNull && !element.isUndefined {
                        // `(String) na.get(i)`; a null is cast fine and
                        // names no data item.
                        return result
                    }
                }
                result.deleteKeys = keys
            }
        }

        if ZinJSON.hasOwn(res, "valid"), let valid = res.forProperty("valid") {
            result.valid = valid.isBoolean && valid.toBool()
        }
        if !result.valid, ZinJSON.hasOwn(res, "errorMessage"),
           let message = res.forProperty("errorMessage"), message.isString {
            result.errorMessage = message.toString()
        }
        return result
    }

    /// `processJsResult` (EditMessageUtils.kt:572-587): the data merged, then
    /// each label removed. Returns every dataId merged, then every one
    /// removed, as `callJS` collects them (:589-606): the merged ones are a
    /// map's keys, each once however many labels reached it, and the removed
    /// ones one per label, repeats included.
    private func applyResult(_ result: JsResult) -> [Int] {
        var changed: [Int] = []
        if let payload = result.payload {
            for dataId in apply(payload, to: template) where !changed.contains(dataId) {
                changed.append(dataId)
            }
        }
        for key in result.deleteKeys {
            if let dataId = remove(key) {
                changed.append(dataId)
            }
        }
        return changed
    }

    /// Android `data.remove(dataItemForKey(key).dataId)`: the item's own
    /// dataId, whichever kind of item it is. Returns that dataId, or nil for
    /// a label no data item has.
    private func remove(_ key: String) -> Int? {
        guard let item = ZinJSON.dataItem(forKey: key, in: template) else { return nil }
        switch item {
        case .meta(let meta):
            if let owner = template.dynamicOwner(ofMetaDataId: meta.dataId) {
                // The slot is the dynamic field's value.
                template.clearValue(of: owner)
                template.willWriteProgrammatically(owner, newValue: ZinSetUp.stringValue(of: owner, temp: template) ?? "")
            } else {
                // Gone from msgData and from the message, not left as "".
                meta.clear()
            }
            return meta.dataId
        case .field(let field):
            if field.valueLivesElsewhere {
                // Its own dataId (EditMessageUtils.kt:578-585), which for a
                // dynamic field isn't where its value is.
                if let meta = template.metaWithId(field.dataId) {
                    meta.clear()
                } else {
                    template.removeExtraItem(id: Int32(field.dataId))
                }
            } else if field is AMSEmbeddedListCardField {
                // A data item of its own, ahead of the list cards
                // (AMSEmbeddedListCard.java:14-17): whatever the map holds at
                // its dataId goes, which is a list card's entries when the
                // card shares that id, and nothing otherwise.
                template.getAllListCards().first { $0.dataId == field.dataId }?.removeAllEntries()
            } else {
                // No value, not the default.
                template.clearValue(of: field)
                template.willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: template) ?? "")
            }
            return field.dataId
        case .listCard(let listCard):
            // The whole MAP_LIST.
            listCard.removeAllEntries()
            return listCard.dataId
        }
    }

    // MARK: - Applying JS results back onto a template (AMSJsAPI.toJava)

    /// One of a template's data items, as `AMSTemplate.dataItems()` lists
    /// them: metadata, then fields, then list cards (AMSTemplate.java:626-641).
    private enum DataItem {
        case meta(AMSMetaData)
        case field(AMSField)
        case listCard(AMSListCard)
    }

    /// The first data item with this external label, the lookup both
    /// `toJava` and `dataItemForKey` make (AMSJsAPI.java:221-229,
    /// AMSTemplate.java:643-660): a metadata entry sharing a field's label
    /// is the one a result reaches.
    private static func dataItem(forKey key: String, in template: AMSTemplate) -> DataItem? {
        if let meta = template.metaWithExLable(exLabel: key) { return .meta(meta) }
        if let field = template.fieldWithExLabel(exLabel: key) { return .field(field) }
        if let listCard = template.listCard(withExternalLabel: key) { return .listCard(listCard) }
        return nil
    }

    /// `toJava(t, no)` then `data.putAll`, onto a template: the root, a
    /// list-card entry's child or a dynamic list's row. Each key in the
    /// object's own order; `null` and `undefined` are skipped, as a Java null
    /// is. Returns the dataIds put, in that order.
    ///
    /// A dynamic choice group sharing a metadata entry's slot takes its label
    /// last: its choices may be among the values being put, and Android only
    /// reads them once they all are (AMSModel.kt:55-83).
    @discardableResult
    private func apply(_ values: JSValue, to target: AMSTemplate) -> [Int] {
        var changed: [Int] = []
        var groupLabels: [(AMSField, String)] = []
        for key in ZinJSON.keys(of: values) {
            guard let item = ZinJSON.dataItem(forKey: key, in: target),
                  let value = values.forProperty(key), !value.isNull, !value.isUndefined else { continue }
            switch item {
            case .meta(let meta):
                // A STRING data item (AMSMetaData.java:26-28): a string is
                // stored, anything else isn't (AMSJsAPI.java:283-290).
                guard value.isString, let s = value.toString() else { continue }
                if let owner = target.dynamicOwner(ofMetaDataId: meta.dataId) {
                    // The metadata's slot is where a dynamic field keeps its
                    // value, so the field is what changes; a dynamic group
                    // reads the string as one of its labels.
                    if owner is AMSChoiceGroupField {
                        groupLabels.append((owner, s))
                    } else {
                        AMSTemplate.applyValue(s, to: owner, attachments: [:], zinData: zinData)
                        target.willWriteProgrammatically(owner, newValue: ZinSetUp.stringValue(of: owner, temp: target) ?? "")
                    }
                } else {
                    meta.set(fromJS: s)
                }
                changed.append(meta.dataId)
            case .field(let field):
                if field.valueLivesElsewhere {
                    // `toJava` puts it at the data item's own dataId
                    // (AMSJsAPI.java:280-289): kept there and sent, but not
                    // the value the field shows. That slot may be a metadata
                    // entry's; otherwise nothing on the form owns it.
                    guard var item = ZinJSON.ownSlotItem(for: field, from: value.toObject() as Any) else { continue }
                    if let meta = target.metaWithId(field.dataId) {
                        item.key = meta.key
                        meta.set(from: item)
                    } else {
                        target.setExtraItem(item)
                    }
                    changed.append(field.dataId)
                } else if applyValue(value, to: field) {
                    target.willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: target) ?? "")
                    changed.append(field.dataId)
                }
            case .listCard(let listCard):
                if setListCardEntries(listCard, from: value, parent: target) {
                    changed.append(listCard.dataId)
                }
            }
        }
        for (owner, label) in groupLabels {
            AMSTemplate.applyValue(label, to: owner, attachments: [:], zinData: zinData)
            target.willWriteProgrammatically(owner, newValue: ZinSetUp.stringValue(of: owner, temp: target) ?? "")
        }
        return changed
    }

    /// `toJava` for one field, by the field's data type. Returns whether a
    /// value was put.
    private func applyValue(_ value: JSValue, to field: AMSField) -> Bool {
        switch field {
        case let text as AMSTextField:
            // STRING: a string only (AMSJsAPI.java:283-290). A number, a
            // boolean or a Date is not put: `data.Hours = 7.5` does nothing.
            guard value.isString else { return false }
            text.stringValue = value.toString()
            return true
        case let choice as AMSChoiceGroupField:
            // INT_LIST: an array only (AMSJsAPI.java:311-338), each string
            // matched against the template's own labels (`getChoices(null)`),
            // never a data value. An empty one clears; one matching nothing
            // selects nothing. Every match goes in, in the array's order,
            // repeats included, an exclusive or popup group's too — rules
            // then see [1, 0] for ["B", "A"] — and the control shows what it
            // can of it. A non-string element never gets this far
            // (`conversionThrows`).
            guard value.isArray else { return false }
            let indices = ZinJSON.elements(of: value)
                .compactMap { $0.isString ? choice.choices.firstIndex(of: $0.toString()).map { Int32($0) } : nil }
            let count = choice.isDynamic ? choice.currentChoices(in: choice.rootTemp).count : choice.choices.count
            choice.setSelections(indices, choiceCount: count)
            return true
        case let range as AMSRangeField:
            // INT: a java.lang.Integer only (AMSJsAPI.java:291-295). Rhino
            // hands every number JS computes back as a Double, so Android
            // only ever takes one passed through unchanged from msgData;
            // JavaScriptCore can't tell the two apart, so any integral number
            // that fits is taken. NaN, Infinity, fractions and strings are
            // not, and `parseInt('')` is NaN, which would trap later.
            guard value.isNumber, let i = ZinJSON.int32(value.toNumber() as Any) else { return false }
            range.setValue = i
            return true
        case let date as AMSDateField:
            // DATE: `jsToJava(value, Date.class)` inside a try/catch
            // (AMSJsAPI.java:300-309): a number or a string throws there and
            // is skipped, and an Invalid Date becomes Date(0). JavaScriptCore
            // hands a JS Date back with a NaN interval for that, which clears
            // the field rather than sending 1970; `new Date(0)` is the epoch,
            // a value like any other.
            guard value.isDate, let d = value.toDate() else { return false }
            if let ms = ZinJSON.epochMillis(d) {
                date.longValue = ms
            } else {
                date.clearStoredValue()
            }
            return true
        case let list as AMSListField:
            return setListSelection(list, from: value)
        default:
            // An attachment, a button, a separator: nothing `toJava` puts.
            return false
        }
    }

    /// JS can assign a list field by the identity id of a row, e.g.
    /// `data['A2JobID'] = msgData.A1JobID.JobID`, or by an object holding the
    /// row, whose id column is read out of it.
    ///
    /// Android `toJava` (AMSJsAPI.java:232-273) stores the id as given, with
    /// no lookup, and only in the list's own id type: a string for a list
    /// with STRING ids, "" included; for one with INT ids a
    /// `java.lang.Integer`, which is what a number passed through from
    /// msgData is — here any integral JS number that fits, as for a range
    /// (`int32`). Anything else changes nothing, so '' on a list with INT
    /// ids leaves the row there. The field then shows the row, or 'Item
    /// Missing From List.' while still sending the new id — an empty one
    /// too; the old row is never kept.
    ///
    /// A dynamic list takes an object as the row itself: each key put at the
    /// list template's data item with that external label, typed by it —
    /// `toJava(list.getTemplate(), obj)` — and kept as the MAP, with no id
    /// read out of it and no lookup (AMSJsAPI.java:239-245). The list-card
    /// entries take the same conversion (`apply`). Anything but an object is
    /// an id there as for any list (:264-273), and shows as missing.
    ///
    /// Returns whether anything was put.
    private func setListSelection(_ listField: AMSListField, from value: JSValue) -> Bool {
        let list = zinData?.getListByNumeric(numericId: listField.listId)
        var idValue = value
        if ZinJSON.isPlainObject(value) {
            guard let list else { return false }
            if list.isDynamic {
                guard let rowTemplate = TranssendSwiftProtoIO.template(fromData: list.template) else { return false }
                apply(value, to: rowTemplate)
                var row = ListItem()
                row.items = ZinMessage.record(of: rowTemplate, zinData: zinData)
                listField.selectRow(row)
                return true
            }
            var idKey = list.identityField
            if idKey.isEmpty, list.identityFieldId != 0,
               let column = list.listItems.first?.items.first(where: { $0.id == Int32(list.identityFieldId) }) {
                idKey = column.key
            }
            if idKey.isEmpty, let firstColumn = list.listItems.first?.items.first {
                idKey = firstColumn.key
            }
            guard let id = value.forProperty(idKey), !id.isNull, !id.isUndefined else { return false }
            idValue = id
        }
        // With no list on the device there is no id type to check against,
        // so either kind is taken.
        let intIds = list.map { $0.identityClassType == .INT }
        let id: ListIdentity
        if idValue.isString, let s = idValue.toString() {
            guard intIds != true else { return false }
            id = ListIdentity(value: s, intValue: nil)
        } else if idValue.isNumber, let i = ZinJSON.int32(idValue.toNumber() as Any) {
            guard intIds != false else { return false }
            id = ListIdentity(value: String(i), intValue: i)
        } else {
            return false
        }
        listField.assign(id, zinData: zinData)
        return true
    }

    /// Android MAP_LIST: an array replaces the list card's entries, each
    /// object built through the child template (AMSJsAPI.java:340-362); a
    /// null element makes none, and an empty array — or a card whose child
    /// template isn't on the device — is ignored. Returns whether the
    /// entries were replaced.
    ///
    /// An entry holds exactly the values the script returned
    /// (`toJava(childTemplate, e)`): no default data, no date defaults and no
    /// JS at creation. Display defaults come later, if and when the entry is
    /// drawn.
    private func setListCardEntries(_ listCard: AMSListCard, from value: JSValue, parent: AMSTemplate) -> Bool {
        guard value.isArray, let zinData else { return false }
        let records = ZinJSON.elements(of: value)
        // The first instance doubles as the check that the child is here.
        var spare = zinData.templateFor(numericId: listCard.childTemplateId)
        guard !records.isEmpty, spare != nil else { return false }
        var entries: [AMSTemplate] = []
        for record in records where ZinJSON.isPlainObject(record) {
            guard let child = spare ?? zinData.templateFor(numericId: listCard.childTemplateId) else { return false }
            spare = nil
            child.parentTemplate = parent
            child.parentListCard = listCard
            child.inheritMessageState(from: parent)
            apply(record, to: child)
            entries.append(child)
        }
        listCard.replaceEntries(with: entries)
        parent.listCardEntriesReplaced(listCard, zinData: zinData, displayed: displayed)
        return true
    }

    /// Whether `toJava` would throw converting `values` for `template`, which
    /// loses the whole result. It only throws where it casts unchecked: each
    /// element of a choice group's non-empty array to String — a number, a
    /// boolean or an object there (AMSJsAPI.java:316-323) — and each element
    /// of a list card's to NativeObject (:347-352), whose entries it converts
    /// the same way, as it does a dynamic list's row (:239-245). A `null` or
    /// `undefined` element reads as a Java null and passes. Checked before
    /// anything is written, since here each value is written as it's read.
    /// (A string built by concatenation is a Rhino ConsString, which throws
    /// in a choice group too; JavaScriptCore can't tell one from a string.)
    private static func conversionThrows(_ values: JSValue, into template: AMSTemplate, zinData: ZinData?) -> Bool {
        for key in keys(of: values) {
            guard let item = dataItem(forKey: key, in: template),
                  let value = values.forProperty(key), !value.isNull, !value.isUndefined else { continue }
            switch item {
            case .meta:
                continue
            case .field(let field):
                if field is AMSChoiceGroupField, value.isArray {
                    if elements(of: value).contains(where: { !$0.isString && !$0.isNull && !$0.isUndefined }) {
                        return true
                    }
                } else if let listField = field as? AMSListField, isPlainObject(value),
                          let list = zinData?.getListByNumeric(numericId: listField.listId), list.isDynamic,
                          let rowTemplate = TranssendSwiftProtoIO.template(fromData: list.template),
                          conversionThrows(value, into: rowTemplate, zinData: zinData) {
                    return true
                }
            case .listCard(let listCard):
                guard value.isArray, let zinData else { continue }
                let records = elements(of: value)
                guard !records.isEmpty, let child = zinData.templateFor(numericId: listCard.childTemplateId) else { continue }
                for record in records where !record.isNull && !record.isUndefined {
                    guard isPlainObject(record) else { return true }
                    if conversionThrows(record, into: child, zinData: zinData) { return true }
                }
            }
        }
        return false
    }

    // MARK: - Reading JS values

    /// An object's own enumerable keys in their order, Rhino's `keySet()`.
    private static func keys(of object: JSValue) -> [String] {
        guard let keys = object.context?.objectForKeyedSubscript("Object")?
            .invokeMethod("keys", withArguments: [object])?.toArray() else { return [] }
        return keys.compactMap { $0 as? String }
    }

    /// An array's elements, holes and `undefined` included as `undefined`.
    private static func elements(of array: JSValue) -> [JSValue] {
        let count = array.forProperty("length")?.toUInt32() ?? 0
        return (0..<count).compactMap { array.atIndex(Int($0)) }
    }

    /// What the `(NativeObject)` casts accept: an ordinary object — a
    /// literal, `Object.create`, `JSON.parse`, an instance of a script's own
    /// constructor. An array, a Date, a function, an Error, a RegExp, a
    /// String object, `Math`, `arguments` or a Map is a class of its own in
    /// Rhino and fails them (checked on Rhino 1.9.1); their built-in tag
    /// tells them apart here.
    private static func isPlainObject(_ value: JSValue) -> Bool {
        guard value.isObject, !value.isArray, !value.isDate,
              let tag = objectPrototype(of: value, "toString")?.invokeMethod("call", withArguments: [value]) else { return false }
        return tag.isString && tag.toString() == "[object Object]"
    }

    /// Rhino's `NativeObject.containsKey`: the object's own property only,
    /// never one it inherits.
    private static func hasOwn(_ object: JSValue, _ key: String) -> Bool {
        objectPrototype(of: object, "hasOwnProperty")?.invokeMethod("call", withArguments: [object, key])?.toBool() ?? false
    }

    private static func objectPrototype(of value: JSValue, _ method: String) -> JSValue? {
        value.context?.objectForKeyedSubscript("Object")?.forProperty("prototype")?.forProperty(method)
    }


    // MARK: - Building the msgData passed into JS

    /// The object a template function receives.
    func msgData() -> [String: Any] {
        ZinJSON.msgData(for: template, zinData: zinData)
    }

    /// `msgData` for any template. Static so a parent builds each list-card
    /// entry's object from the entry itself, without a JS context per entry:
    /// entries are hydrated when the message loads, so every JS run of a
    /// template with entries builds them all.
    static func msgData(for template: AMSTemplate, zinData: ZinData?) -> [String: Any] {
        var dictionaryToEncode: [String: Any] = [:]

        // Metadata values are part of the message data the server-side JS expects
        // (e.g. msgData.SelectedPlantItemModel). Add them first so a real field with
        // the same external label would still take precedence. Only what the
        // data map holds, blank or not: a server-sent "" is there, metadata
        // nothing ever set or that JS deleted isn't.
        if let allMeta = template.metaData {
            for meta in allMeta where meta.hasValue {
                if let value = meta.jsValue {
                    dictionaryToEncode[meta.key] = value
                }
            }
        }

        for field in template.getAllFields() {
            guard let label = field.externalLabel, !label.isEmpty else { continue }
            // A slot several fields share is one entry of the data map, which
            // `toJS` labels with the first data item whose dataId is its key
            // (AMSJsAPI.java:389-395): a later field there has no label of
            // its own in msgData.
            if !field.valueLivesElsewhere, template.slotSharers(of: field).count > 1,
               template.fieldWithDataId(field.dataId) !== field { continue }

            if field.valueLivesElsewhere {
                // `toJS` labels each data map entry with the data item whose
                // dataId is its key (AMSJsAPI.java:389-395): a dynamic field's
                // value shows under whatever owns its valueDataId — the
                // metadata above, typically — and its own label carries only
                // what JS put at its dataId.
                if let own = template.extraItems.first(where: { $0.id == Int32(field.dataId) }),
                   let value = ZinJSON.ownSlotJSValue(own, of: field) {
                    dictionaryToEncode[label] = value
                }
            } else if let held = field.passthroughItem, !(field is AMSListField) {
                // A value of another type the message put here reaches JS as
                // that type — an INT at a text field as a number
                // (AMSJsAPI.java:419-431) — or not at all where toJS has no
                // case for it. A list field's is looked up as an id, finds no
                // row and is left out (:399-415).
                if let value = ZinJSON.heldJSValue(held) {
                    dictionaryToEncode[label] = value
                }
            } else if let txtField = field as? AMSTextField {
                // Only a value the data map holds: typing that leaves nothing
                // but whitespace removes it (AMSUITextField.kt:463-468), while
                // a "" put by JS or a remote load is there and passed.
                if let value = txtField.storedValue {
                    dictionaryToEncode[label] = value
                }
            } else if let dateField = field as? AMSDateField {
                // Android: `new Date(ms)`, the epoch included; absent when
                // unset so `if (msgData.d)` is false.
                if dateField.hasValue {
                    dictionaryToEncode[label] = Date(timeIntervalSince1970: Double(dateField.longValue) / 1000.0)
                }
            } else if let rangeField = field as? AMSRangeField {
                // Absent until the data map holds one, as for a date.
                if rangeField.hasValue {
                    dictionaryToEncode[label] = Double(rangeField.setValue)
                }
            } else if let choiceField = field as? AMSChoiceGroupField {
                // The template's labels of the selection (`getChoices(null)`,
                // AMSJsAPI.java:432-446), never data values: Android reads
                // none, and the gateway strips the option that asked for
                // them. Present once the data map has an entry for the group,
                // `[]` with nothing selected, and absent before (`hasDataEntry`).
                // In the order the data holds them, repeats included, and
                // only those the choices have.
                guard choiceField.hasDataEntry else { continue }
                let selected = ZinSetUp.selectedIndices(of: choiceField).map { Int($0) }
                dictionaryToEncode[label] = selected.filter { $0 >= 0 && $0 < choiceField.choices.count }.map { choiceField.choices[$0] }
            } else if let media = field as? AMSMediaField {
                // A received photo's uuid with no bytes is the plain STRING
                // Android's data map holds, which toJS passes as it is
                // (AMSJsAPI.java:419-423). An attachment — captured,
                // restored or remote-loaded with its bytes — it leaves out
                // (:478-484).
                if let uuid = media.uploadedString {
                    dictionaryToEncode[label] = uuid
                }
            } else if let listField = field as? AMSListField {
                // The selected list row is exposed as a nested object keyed by each
                // column's external label, e.g. msgData.JobNo.JobNumber. Omitted when
                // nothing is selected so `if (msgData.JobNo)` is false, matching the web.
                if let row = ZinJSON.jsRow(of: listField, zinData: zinData) {
                    dictionaryToEncode[label] = row
                }
            }
        }

        // Android MAP_LIST: each list card is an array of its entries, every
        // entry marshalled through the child template (AMSJsAPI.java:461-477)
        // — labels for choices, rows for list fields, dates as Date. Present
        // whenever the data holds the list, so `[]` once the last entry is
        // deleted. Rows whose child template is missing aren't passed at all,
        // as Android skips a card with no child template.
        for listCard in template.getAllListCards() {
            if let held = listCard.passthroughItem {
                // A value there that is no list goes by its type, under the
                // first data item with the card's dataId — a field sharing it,
                // such as the card's embedded placeholder, comes before the
                // card (AMSTemplate.java:626-641) — or not at all where toJS
                // has no case for it.
                let owner = template.fieldWithDataId(listCard.dataId)?.externalLabel ?? listCard.externalLabel
                if let owner, !owner.isEmpty, let value = ZinJSON.heldJSValue(held) {
                    dictionaryToEncode[owner] = value
                }
                continue
            }
            guard let label = listCard.externalLabel, !label.isEmpty, listCard.isHydrated,
                  listCard.entryListInData || !listCard.templates.isEmpty else { continue }
            dictionaryToEncode[label] = listCard.templates.map { entry in
                ZinJSON.msgData(for: entry, zinData: zinData)
            }
        }
        return dictionaryToEncode
    }

    // MARK: - Conversion helpers

    /// The row `toJS` gives JS for a list field (AMSJsAPI.java:397-415): a
    /// MAP the field holds is the row as it is (:405-407) — a dynamic
    /// list's, or one a list keyed by id can't show — and an id is looked up
    /// (:409). Nil while no row answers, so the key is left out.
    ///
    /// The lookup is typed, as Android's is (ListsManager.java:118-127): an
    /// id a dynamic list shows as missing still finds its row here, and one
    /// of the wrong type for the list finds none.
    static func jsRow(of listField: AMSListField, zinData: ZinData?) -> [String: Any]? {
        let list = zinData?.getListByNumeric(numericId: listField.listId)
        let row: [MessageItem]
        if let resolved = listField.listItm {
            row = resolved.items
        } else if let held = listField.passthroughItem, held.type == .MAP, let map = held.mapArrayValue.first {
            row = map.items
        } else if let list, list.isDynamic, let id = listField.rawIdentity,
                  list.identityClassType == .INT ? id.intValue != nil : list.identityClassType == .STRING && id.intValue == nil,
                  let found = zinData?.listItem(inList: listField.listId, matchingId: id.value) {
            row = found.items
        } else {
            return nil
        }
        return jsObject(row, template: list.flatMap { TranssendSwiftProtoIO.template(fromData: $0.template) }, zinData: zinData)
    }

    /// Android `toJS(template, data)` over a data map rather than a live form
    /// (AMSJsAPI.java:381-497): each value under the external label of the
    /// template's data item whose dataId is its key — metadata, then fields,
    /// then list cards (AMSTemplate.java:627-641) — and passed by its type:
    /// STRING, INT, LONG and DATE as such, an INT_LIST as a choice group's
    /// labels (else the ints), a list field's value as its row, a list card's
    /// as its entries. A key no data item has, a STRING_LIST and a bare MAP
    /// are left out. A MAP from another client carries no column keys, which
    /// is why the template is what names them.
    ///
    /// With no template to go by — a list the device has no template for,
    /// where Android fails — each column goes under its own key, as rows
    /// always have here.
    ///
    /// `depth` counts the rows this one sits inside (see `maxRowDepth`).
    static func jsObject(_ items: [MessageItem], template: AMSTemplate?, zinData: ZinData?, depth: Int = 0) -> [String: Any] {
        var object: [String: Any] = [:]
        guard let template else {
            for mi in items where !mi.key.isEmpty {
                object[mi.key] = jsValue(for: mi)
            }
            return object
        }
        let fields = template.getAllFields()
        let listCards = template.getAllListCards()
        for mi in items {
            let dataId = Int(mi.id)
            if let meta = template.metaWithId(dataId) {
                guard !meta.key.isEmpty, let value = rowJSValue(mi, choices: nil) else { continue }
                object[meta.key] = value
            } else if let field = fields.first(where: { $0.dataId == dataId }) {
                guard let label = field.externalLabel, !label.isEmpty else { continue }
                if let listField = field as? AMSListField {
                    if let row = nestedRow(mi, of: listField, zinData: zinData, depth: depth) {
                        object[label] = row
                    }
                } else if let value = rowJSValue(mi, choices: (field as? AMSChoiceGroupField)?.choices) {
                    object[label] = value
                }
            } else if let listCard = listCards.first(where: { $0.dataId == dataId }) {
                guard let label = listCard.externalLabel, !label.isEmpty else { continue }
                guard mi.type == .MAPARRAY else {
                    // No list: passed by its type, as a card's held value is.
                    if let value = rowJSValue(mi, choices: nil) { object[label] = value }
                    continue
                }
                // Only read here, so one child template serves every entry.
                guard let child = zinData?.templateFor(numericId: listCard.childTemplateId) else { continue }
                object[label] = mi.mapArrayValue.map { entry in
                    jsObject(entry.items, template: child, zinData: zinData, depth: depth + 1)
                }
            }
        }
        return object
    }

    /// `toJS` by value type for one column of a row (AMSJsAPI.java:419-455).
    private static func rowJSValue(_ item: MessageItem, choices: [String]?) -> Any? {
        switch item.type {
        case .STRING, .INT, .LONG, .DATE:
            return jsValue(for: item)
        case .INTARRAY:
            guard let choices else { return item.intArrayValue.map { Int($0) } }
            return item.intArrayValue.map { Int($0) }.filter { $0 >= 0 && $0 < choices.count }.map { choices[$0] }
        default:
            return nil
        }
    }

    /// How many rows deep `toJS` goes. A list whose template has a list
    /// field on the same list — an employee's manager — finds a row by id at
    /// every level, and a row that names itself, or two that name each
    /// other, would never end: Android recurses without limit and overflows
    /// its stack there (AMSJsAPI.java:409-413). No script reads this deep.
    private static let maxRowDepth = 8

    /// A list field inside a row: its MAP, or the row its id finds, as that
    /// list's object (AMSJsAPI.java:397-415). Left out past `maxRowDepth`.
    private static func nestedRow(_ item: MessageItem, of listField: AMSListField, zinData: ZinData?, depth: Int) -> [String: Any]? {
        guard depth < maxRowDepth, let zinData, let list = zinData.getListByNumeric(numericId: listField.listId) else { return nil }
        let row: [MessageItem]
        if item.type == .MAP {
            guard let map = item.mapArrayValue.first else { return nil }
            row = map.items
        } else if list.identityClassType == .INT ? item.type == .INT : list.identityClassType == .STRING && item.type == .STRING,
                  let found = zinData.listItem(inList: listField.listId, matchingId: ZinJSON.idString(item)) {
            row = found.items
        } else {
            return nil
        }
        return jsObject(row, template: TranssendSwiftProtoIO.template(fromData: list.template), zinData: zinData, depth: depth + 1)
    }

    private static func jsValue(for item: MessageItem) -> Any {
        switch item.type {
        case .STRING:
            return item.stringValue
        case .STRINGARRAY:
            return item.stringArrayValue
        case .INT, .BYTES:
            return Int(item.intValue)
        case .INTARRAY:
            return item.intArrayValue.map { Int($0) }
        case .LONG:
            return Double(item.longValue)
        case .DATE, .TIMESTAMP:
            return Date(timeIntervalSince1970: Double(item.longValue) / 1000.0)
        case .DOUBLE:
            return item.doubleValue
        case .FLOAT:
            return Double(item.floatValue)
        case .BOOLEAN:
            return item.intValue != 0
        case .MAPARRAY:
            return item.mapArrayValue.map { row -> [String: Any] in
                var record: [String: Any] = [:]
                for mi in row.items where !mi.key.isEmpty { record[mi.key] = jsValue(for: mi) }
                return record
            }
        default:
            return item.stringValue
        }
    }

    /// Android `toJS` by value type for a field's held value: STRING, INT,
    /// LONG, a non-choice INT_LIST and DATE are passed; a MAP ("what do
    /// here?"), a STRING_LIST and a MAP_LIST at a field's id are not
    /// (AMSJsAPI.java:417-488).
    static func heldJSValue(_ item: MessageItem) -> Any? {
        switch item.type {
        case .STRING, .INT, .LONG, .INTARRAY, .DATE: return jsValue(for: item)
        default:                                     return nil
        }
    }

    /// What `toJava` stores at a dynamic field's own dataId, typed by the
    /// field (AMSJsAPI.java:280-331): a text field takes only a string; a
    /// choice group takes an array, matched against its template choices,
    /// an empty one an empty list. Anything else is not stored.
    static func ownSlotItem(for field: AMSField, from val: Any) -> MessageItem? {
        var item = MessageItem(id: Int32(field.dataId), key: field.key, type: .UNKNOWN, stringValue: "", stringArrayValue: [],
                               intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        if field is AMSTextField, let s = val as? String {
            item.type = .STRING
            item.stringValue = s
            return item
        }
        if let choice = field as? AMSChoiceGroupField, let values = val as? [Any] {
            item.type = .INTARRAY
            item.intArrayValue = values.compactMap { ($0 as? String).flatMap { choice.choices.firstIndex(of: $0) } }.map { Int32($0) }
            return item
        }
        return nil
    }

    /// `toJS` for what sits at a dynamic field's own dataId: an INT_LIST as
    /// the choice group's template labels (AMSJsAPI.java:432-446), anything
    /// else by its type.
    static func ownSlotJSValue(_ item: MessageItem, of field: AMSField) -> Any? {
        if item.type == .INTARRAY, let choice = field as? AMSChoiceGroupField {
            return item.intArrayValue.map { Int($0) }.filter { $0 >= 0 && $0 < choice.choices.count }.map { choice.choices[$0] }
        }
        return heldJSValue(item)
    }

    /// String form of a list row's identity value, for matching against an id from JS.
    static func idString(_ item: MessageItem) -> String {
        switch item.type {
        case .INT, .BYTES:
            return String(item.intValue)
        case .LONG, .DATE, .TIMESTAMP:
            return String(item.longValue)
        case .STRING:
            return item.stringValue
        case .MAP, .MAPARRAY:
            // A row (a dynamic list's value) or rows: no id at all, where
            // the fallback below read one as "0".
            return ""
        default:
            return item.stringValue.isEmpty ? String(item.intValue) : item.stringValue
        }
    }

    /// Epoch milliseconds for a Date from JS, or nil when there are none:
    /// `new Date(undefined)` arrives as an NSDate whose interval is NaN, and
    /// `Int64(NaN)` is a runtime trap, not a zero.
    nonisolated static func epochMillis(_ date: Date) -> Int64? {
        let ms = date.timeIntervalSince1970 * 1000
        guard ms.isFinite, abs(ms) < 9.2e18 else { return nil }
        return Int64(ms)
    }

    /// A JS number that is exactly an Int32 — the only thing Android takes for
    /// an INT item (`value instanceof Integer`, AMSJsAPI.java:291-295). A
    /// boolean, NaN, ±Infinity, a fraction, anything outside Int32 and any
    /// string are nil.
    nonisolated static func int32(_ val: Any) -> Int32? {
        guard let n = val as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        guard d.isFinite, d.rounded() == d else { return nil }
        return Int32(exactly: d)
    }
}
