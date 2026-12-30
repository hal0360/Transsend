//
//  AMSTextInputFilter.swift
//  Transsend iOS
//
//  Android's input filters for an editable text field, run on one edit.
//

import Foundation

/// The filters Android installs on a text field's EditText, applied to one
/// edit the way `SpannableStringBuilder.replace` applies them: each filter
/// sees the replacement the one before let through, and a filter that
/// returns "" leaves the replaced range empty. In order (AMSUITextField.kt:
/// 90-101, 226-227; `TextView.setFilters` appends the key listener last):
///
/// 1. `InputFilter.LengthFilter(maxSize)` — keeps as much of the insertion as
///    fits, counted in UTF-16 units as Java counts them.
/// 2. `DecimalFilter` — for a decimal field with maxDecimalPoints > 0.
/// 3. The key listener the input type implies: `DigitsKeyListener` (signed,
///    and decimal for DECIMAL) for numbers, `DialerKeyListener` for phone.
///    Text, email and URL fields have none.
///
/// SwiftUI only reports the text before and after, so the edit is recovered
/// as the span between their common prefix and suffix. Whole characters are
/// kept or dropped, so nothing is ever cut through the middle of one.
struct AMSTextInputFilter: Equatable {

    enum Characters: Equatable {
        case any
        case number(signed: Bool, decimal: Bool)
        case phone
    }

    /// nil is no limit.
    let maxLength: Int?
    /// Only a value above 0 filters (DecimalFilter.java:27).
    let maxDecimalPlaces: Int?
    let characters: Characters

    /// `DialerKeyListener.CHARACTERS`.
    private static let dialerCharacters: Set<Character> = Set("0123456789#*+-(),/N. ;")
    private static let digits: Set<Character> = Set("0123456789")
    /// The en locale's minus and plus, the sign characters `DigitsKeyListener`
    /// takes. The decimal point stays "." in every locale: Android takes the
    /// locale's separator, and a "," typed there never passes validation.
    private static let signs: Set<Character> = ["-", "+"]

    /// One edit: `dest[start..<end]` replaced by `source`.
    struct Edit {
        let dest: [Character]
        let start: Int
        let end: Int
        let source: [Character]
    }

    static func edit(from old: String, to new: String) -> Edit {
        let o = Array(old), n = Array(new)
        var prefix = 0
        while prefix < o.count, prefix < n.count, o[prefix] == n[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < o.count - prefix, suffix < n.count - prefix,
              o[o.count - 1 - suffix] == n[n.count - 1 - suffix] { suffix += 1 }
        return Edit(dest: o, start: prefix, end: o.count - suffix, source: Array(n[prefix..<(n.count - suffix)]))
    }

    /// The text the control should hold once the user has changed `old` to
    /// `new`: `new` when every filter lets it through.
    func apply(old: String, new: String) -> String {
        guard old != new else { return new }
        let edit = Self.edit(from: old, to: new)
        var replacement = edit.source
        if let out = lengthFilter(replacement, edit) { replacement = out }
        if let out = decimalFilter(replacement, edit) { replacement = out }
        if let out = characterFilter(replacement, edit) { replacement = out }
        return String(edit.dest[..<edit.start]) + String(replacement) + String(edit.dest[edit.end...])
    }

    /// `value` as `setText` shows it: through the length filter alone (the
    /// key listener isn't among `TextView.mFilters` there), so a longer JS,
    /// remote or scanned value shows cut while the data keeps it whole.
    func lengthLimited(_ value: String) -> String {
        let edit = Edit(dest: [], start: 0, end: 0, source: Array(value))
        guard let out = lengthFilter(edit.source, edit) else { return value }
        return String(out)
    }

    // MARK: - The filters. nil lets the replacement through unchanged.

    private static func utf16Count<S: Sequence>(_ chars: S) -> Int where S.Element == Character {
        chars.reduce(0) { $0 + $1.utf16.count }
    }

    /// `InputFilter.LengthFilter.filter`.
    private func lengthFilter(_ source: [Character], _ edit: Edit) -> [Character]? {
        guard let maxLength else { return nil }
        let kept = Self.utf16Count(edit.dest) - Self.utf16Count(edit.dest[edit.start..<edit.end])
        let keep = maxLength - kept
        if keep <= 0 { return [] }
        if keep >= Self.utf16Count(source) { return nil }
        var out: [Character] = []
        var used = 0
        for c in source {
            let units = c.utf16.count
            if used + units > keep { break }
            out.append(c)
            used += units
        }
        return out
    }

    /// `DecimalFilter.filter` (DecimalFilter.java:37-49): once the text has a
    /// ".", an insertion that would leave more than maxDecimalPlaces characters
    /// after that "."'s old position is refused. The position is the old
    /// one, so typing a digit in front of the "." counts against the places
    /// too, as it does there. Where Android's substring would start past the
    /// end and throw, nothing is past the "." and the insertion stands.
    private func decimalFilter(_ source: [Character], _ edit: Edit) -> [Character]? {
        guard let places = maxDecimalPlaces, places > 0, !source.isEmpty,
              let dot = edit.dest.firstIndex(of: ".") else { return nil }
        let dotOffset = Self.utf16Count(edit.dest[..<dot])
        let result = Self.utf16Count(edit.dest[..<edit.start]) + Self.utf16Count(source)
            + Self.utf16Count(edit.dest[edit.end...])
        return result - (dotOffset + 1) > places ? [] : nil
    }

    private func characterFilter(_ source: [Character], _ edit: Edit) -> [Character]? {
        switch characters {
        case .any:
            return nil
        case .phone:
            return Self.accepted(source, Self.dialerCharacters)
        case .number(let signed, let decimal):
            var allowed = Self.digits
            if signed { allowed.formUnion(Self.signs) }
            if decimal { allowed.insert(".") }
            let out = Self.accepted(source, allowed)
            return Self.signAndPoint(out ?? source, edit, changed: out != nil)
        }
    }

    /// `NumberKeyListener.filter`: drop every character the keyboard doesn't
    /// take; a single refused character leaves nothing.
    private static func accepted(_ source: [Character], _ allowed: Set<Character>) -> [Character]? {
        guard source.contains(where: { !allowed.contains($0) }) else { return nil }
        if source.count == 1 { return [] }
        return source.filter { allowed.contains($0) }
    }

    /// The rest of `DigitsKeyListener.filter`: a sign only as the very first
    /// character and only one, nothing typed in front of an existing sign,
    /// and one "." at most.
    private static func signAndPoint(_ source: [Character], _ edit: Edit, changed: Bool) -> [Character]? {
        var sign = -1
        var point = -1
        for i in 0..<edit.start {
            let c = edit.dest[i]
            if signs.contains(c) { sign = i } else if c == "." { point = i }
        }
        for i in edit.end..<edit.dest.count {
            let c = edit.dest[i]
            if signs.contains(c) { return [] } else if c == "." { point = i }
        }
        var stripped: [Character]?
        for i in stride(from: source.count - 1, through: 0, by: -1) {
            let c = source[i]
            var strip = false
            if signs.contains(c) {
                if i != 0 || edit.start != 0 || sign >= 0 { strip = true } else { sign = i }
            } else if c == "." {
                if point >= 0 { strip = true } else { point = i }
            }
            if strip {
                if source.count == 1 { return [] }
                if stripped == nil { stripped = source }
                stripped?.remove(at: i)
            }
        }
        if let stripped { return stripped }
        return changed ? source : nil
    }
}
