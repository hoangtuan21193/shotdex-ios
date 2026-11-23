import Foundation

/// View › Group by Day (FS-18.02 §1, AC-31): whether the Library grid is cut
/// into day sections under "Monday, September 28 · Kyoto · 48 photos" headers,
/// or runs as one flat grid. On by default; the choice is remembered.
enum LibraryDayGrouping {
    /// The remembered choice (`UserDefaults`, read by `@AppStorage`).
    static let defaultsKey = "libraryGroupsByDay"
    static let defaultValue = true

    /// Day headers show when the user wants them **and** a day means
    /// something here: an album or smart album is one run of photos, and a
    /// size or name order puts neighbours days apart (FS-01.05 §5.1). On This
    /// Day keeps its sections whatever the toggle says — they are its years.
    static func showsDayHeaders(groupsByDay: Bool, isCollection: Bool, isDateOrdered: Bool, isOnThisDay: Bool) -> Bool {
        if isOnThisDay { return true }
        return groupsByDay && !isCollection && isDateOrdered
    }
}
