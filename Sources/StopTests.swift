#if TESTING
enum StopTests {
    static func run(_ t: (String, Bool) -> Void) {
        for s in ["Stop.", "Eve, stop.", "Please stop.", "I said stop.", "Eve, I said stop!", "Stop now.", "stop stop stop", "Can you make it stop?", "No, stop it.", "Stop, please stop.", "I told you to stop", "okay stop that now", "Never mind."] { t("stops: \(s)", Model.stops(s)) }
        for s in ["Don't stop.", "Stop the music", "Never stop", "stop the video at the end", "when does it stop", "Bus stop", "Make it bigger", "I said no", "make that", "find the nearest stop", "stop sign", "Set a stop watch"] { t("isn't a bare stop: \(s)", !Model.stops(s)) }
        for s in ["Top.", "Stopped.", "Eve, top."] { t("nearly stop: \(s)", Model.nearly(s)) }
        for s in ["Job.", "Talk.", "Shop", "Step", "Stuff", "Top of the page", "Go to the top", "Open Shop", "Mail", "Up", "Yes", "Play", "Next", "talk to Sam", "", "Pop music"] { t("not nearly stop: \(s)", !Model.nearly(s)) }
        for s in ["Stop listening.", "Go away", "Eve, turn yourself off", "Turn off eve please", "Bye, Eve."] { t("eve goes: \(s)", Model.leaves(s)) }
        for s in ["Turn off the lights", "Turn off Wi-Fi", "Turn it off", "Go away message in Outlook", "stop listening to this song", "Open the go away page"] { t("not about eve: \(s)", !Model.leaves(s)) }
    }
}
#endif
