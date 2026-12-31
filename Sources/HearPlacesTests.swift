#if TESTING
import Foundation
/// Repairs, doubts, and above all what must be left alone.
enum HearPlacesTests {
    static func run(_ t: (String, Bool) -> Void) {
        func says(_ h: String, _ o: String...) -> String { Cities.fix(h, others: o).map { ($0.sure ? "sure " : "ask ") + $0.text } ?? "same" }
        func check(_ want: String, _ h: String, _ o: String...) { let r = Cities.fix(h, others: o).map { ($0.sure ? "sure " : "ask ") + $0.text } ?? "same"; t("places: \(h) -> \(r)", r == want) }
        check("sure What's the weather in Bali?", "What's the weather in Bully?", "What's the weather in Bali")
        check("ask What's the weather in Bali?", "What's the weather in Bari?", "What's the weather in Bali")
        check("sure Find flights from Dubai to Mumbai.", "Find flights from Dubay to Mumbay.")
        check("sure How far is Leeds from Manchester?", "How far is Leads from Manchester?", "How far is Leeds from Manchester")
        check("sure Show me Phuket on the map.", "Show me Pooket on the map.", "Show me Phuket on the map")
        check("sure What time is it in Singapore?", "What time is it in Zingapore?", "What time is it in Singapore")
        check("sure What's the weather in Bali, Indonesia?", "What's the weather in Bully, Indonesia?", "What's the weather in Bali, Indonesia")
        // Two places in one sentence, the last one heard as two words: this once read past the end.
        _ = says("How far is Sharjah from a line", "How far is shaja from align?", "Sharjah from a line", "Alain?")
        for x in ["What's the weather in Nice?", "What's the weather in Reading tomorrow?", "Will it rain in Bath this weekend?", "What's the weather in the morning?", "Is it cold in my room?", "How far is work from home?", "Give me directions to the nearest pharmacy.",
                  "Give me directions to Walmart.", "Show me my photos on the map", "Play Hot in Herre by Nelly", "Copy the text from Mali to Bali", "Change my flight from Monday to Tuesday", "Set a timer for fifteen minutes", "", "?"] { t("places: left alone: \(x)", Cities.fix(x, others: [x]) == nil) }
        t("places: agreed", Cities.fix("What's the weather in Boston?", others: ["What's the weather in Boston", "Austin?", "Bostin?"]) == nil)
        t("places: autumn is no city", Cities.fix("Will it be cold in autumn", others: ["Will it be cold in Austin"]) == nil)
    }
}
#endif
