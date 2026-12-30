//
//  ZinPhone.swift
//  Transsend iOS
//
//  Created on 4/09/25.
//

import Foundation

/// Turns the value of a PHONE-constrained field into something the system
/// dialler will accept.
///
/// `constraint: PHONE` on a text field is the *only* signal used — no sniffing
/// of labels or values — so whether a number is callable stays a server-side
/// decision made once per template. The Employee Phone List template
/// (`MMSEmpPhoneList`) marks its `MobileNo` field that way; nothing about that
/// template is special-cased here.
///
/// iOS needs no permission for this: a `tel:` URL hands the number to the
/// phone app, which shows its own "Call …?" confirmation before dialling.
/// (The Android client's `AMSCallCommand` path uses `ACTION_CALL`, which dials
/// immediately and so has to hold `CALL_PHONE` — the iOS side deliberately
/// doesn't need an equivalent.)
enum ZinPhone {

    /// Below this many digits the value is assumed to be something other than a
    /// number — a blank, an "N/A", an extension on its own — and no call
    /// affordance is offered.
    private static let minimumDigits = 3

    /// Kept from the server's formatting: digits, plus the DTMF characters that
    /// mean something to a dialler (`,` and `;` pause, `*`/`#` tone). A leading
    /// `+` is handled separately since it is only meaningful in first position.
    private static let dialCharacters = CharacterSet(charactersIn: "0123456789,;*#")

    /// Safe unencoded in a `tel:` URL. `,`, `;` and `#` are not — `#` would
    /// start a fragment and truncate the number — so they percent-encode.
    private static let urlSafeCharacters = CharacterSet(charactersIn: "0123456789+*")

    /// A `tel:` URL for `raw`, or nil when there is nothing worth dialling.
    ///
    /// Spaces, brackets and dashes are stripped rather than rejected: server
    /// data arrives as "(03) 9555 1234", "+61 412 345 678", "0412-345-678".
    static func dialURL(from raw: String?) -> URL? {
        dialURL(from: raw, minimumDigits: minimumDigits)
    }

    /// The URL a call command dials: any value that isn't blank, as
    /// Android's `placeCall` dials it (EditMessageUtils.kt:1109-1118), a
    /// short code or a two-digit number included. Nil only for none or a
    /// blank one, "No number defined". Still stripped to what a `tel:` URL
    /// can carry.
    static func callURL(from raw: String?) -> URL? {
        dialURL(from: raw, minimumDigits: 0)
    }

    private static func dialURL(from raw: String?, minimumDigits: Int) -> URL? {

        guard let raw else { return nil }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let kept = String(String.UnicodeScalarView(trimmed.unicodeScalars.filter { dialCharacters.contains($0) }))
        guard kept.filter({ $0.isNumber }).count >= minimumDigits else { return nil }

        let number = (trimmed.hasPrefix("+") ? "+" : "") + kept
        guard let encoded = number.addingPercentEncoding(withAllowedCharacters: urlSafeCharacters) else { return nil }

        return URL(string: "tel:" + encoded)
    }

    /// Whether `raw` is worth offering a call button for.
    static func canDial(_ raw: String?) -> Bool {
        return dialURL(from: raw) != nil
    }

    /// Whether the server marked this field as holding a phone number. The
    /// value it is to be called with is the caller's business: a form field
    /// carries its own live `stringValue`, a list row's value comes from the
    /// record rather than the template.
    static func isPhoneField(_ field: AMSField?) -> Bool {
        return (field as? AMSTextField)?.constraint == .phone
    }

}
