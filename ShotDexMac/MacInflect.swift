import Foundation

/// A localized string with its "^[3 photo](inflect: true)" made singular or plural —
/// `String(localized:)` leaves that markup as typed, `AttributedString` applies it.
enum MacInflect {
    static func string(_ value: String.LocalizationValue, comment: StaticString) -> String {
        String(AttributedString(localized: value, comment: comment).characters)
    }
}
