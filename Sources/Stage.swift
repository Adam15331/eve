import Foundation

/// For showing eve to a room: people talk and laugh, and none of that is meant for eve.
/// While it is on, eve only does what is surely an order of a kind it knows, or what starts with its name. It doesn't update itself either.
enum Stage {
    private static let key = "stageMode"
    #if TESTING
    static var fake = false
    static var on: Bool { get { fake } set { fake = newValue } }
    #else
    static var on: Bool { get { UserDefaults.standard.bool(forKey: key) } set { UserDefaults.standard.set(newValue, forKey: key) } }
    #endif
    // The name as the listeners write it when it is said fast.
    private static let name = try! NSRegularExpression(pattern: #"^\W*(?:(?:hey|hi|ok|okay|so|and|now|right|alright)\W+){0,2}(?:eve|eves|eave|eevee|evie|jarvis)\b(?!['’]s\b)"#, options: .caseInsensitive)
    static func named(_ s: String) -> Bool { name.hits(s) }
    /// Whether this is meant for eve. `sure`: it is an order eve can do at once, whoever is listening.
    static func meant(_ s: String, _ other: String = "", sure: Bool) -> Bool { !on || sure || named(s) || named(other) }
}
