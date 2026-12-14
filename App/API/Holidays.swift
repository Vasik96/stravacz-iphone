import Foundation

// Days the canteen does not cook. Canteens (Czech and Slovak) write them in different ways, e.g.
//   Oběd 1 "Státní svátek" + Oběd 2 "nevaří se - Den obnovy samostatného českého státu"
//   one meal "nevaří se - svátek Den vzniku samostatného československého státu"
//   "nevaří se" for every meal
// Strava marks most of them with omezeniObj.den = "VP", but not all canteens or versions do.

let csLocale = Locale(identifier: "cs_CZ")

/// "nevaří se", "zavřeno"… at the start of a meal name, with the separator after it.
private let notCookingPrefix = #"^\s*(nevaří\s+se|nevarí\s+se|nevari\s+se|nevaříme|nevarime|zavřeno|zavreno|nevarí\s+sa|nevari\s+sa|nevaríme|zatvorené|zatvorene)\s*[-–—:,.]*\s*"#
private let holidayStart = #"^\s*(státní\s+svátek|statni\s+svatek|svátek|svatek|štátny\s+sviatok|statny\s+sviatok|sviatok|prázdniny|prazdniny)(?![\p{L}\p{N}])"#
/// Generic slot labels ("Oběd 2") that are not real text.
private let slotLabel = #"^(oběd|obed|polévka|polevka|polievka|jídlo|jidlo|jedlo)\s*\d*$"#

/// Whether a meal name only says that the canteen does not cook (or that it is a holiday).
func isNotCookingName(_ name: String) -> Bool {
    name.matches(notCookingPrefix) || name.matches(holidayStart)
}

/// A day off: the day code says so ("VP"), or every main meal of the day says the canteen does not
/// cook. A single real meal next to a "nevaří se" one keeps the day a normal day.
func isDayOff(dayCode: String, mainMealNames: [String]) -> Bool {
    dayCode == "VP" || (!mainMealNames.isEmpty && mainMealNames.allSatisfy(isNotCookingName))
}

/// What the canteen wrote for a day off, without the "nevaří se -" part, capitalized and without
/// repeats. Empty when the day only says "nevaří se".
func holidayLines(_ mainMealNames: [String]) -> [String] {
    var seen = Set<String>()
    return mainMealNames
        .map { name in
            var line = name.replacingOccurrences(of: notCookingPrefix, with: "", options: [.regularExpression, .caseInsensitive]).trimmed
            while let first = line.first, "-–—:,.".contains(first) { line.removeFirst() }
            return line.trimmed
        }
        .filter { !$0.isEmpty && !$0.matches(slotLabel) }
        .map { $0.prefix(1).uppercased(with: csLocale) + $0.dropFirst() }
        .filter { seen.insert($0.lowercased(with: csLocale)).inserted }
}
