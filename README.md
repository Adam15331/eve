<p align="center"><img src="images/header.png" alt="eve. Say it. Your Mac does it." width="900"></p>

# **Your Mac, by voice. Connect your own Claude or ChatGPT, and eve clicks and types it for you.**

**Click it, say what you want, and it happens.** No chat window and hardly any reading.

- "Make a 30 second rough cut of these clips with music"
- "Put football practice in my calendar on Friday from 4 to 6"
- "Open my Watch Later and play the volcano one"
- "Remind me to call the dentist tomorrow at 5"

Everyday things happen at once, without asking an AI. For everything else, eve connects to your own Claude or ChatGPT, which looks at your screen and does the job.

**eve is new and made by one person with a lot of help from AI.** Expect rough edges, and please report them.

## What you need

- A Mac with an Apple chip and macOS 26
- One AI: [Claude Code](https://claude.com/claude-code), signed in with your own Claude plan, **or** the [ChatGPT app](https://chatgpt.com/download), opened and signed in (it includes Codex). No API key is needed
- English. eve understands only English, and its captions are only for videos in English

eve itself is free. Claude and ChatGPT are not part of it, and what you ask counts towards your own plan. Check Anthropic's or OpenAI's terms for how your plan may be used with other apps. With both installed, eve uses Claude; click your pet and choose **Think with** to switch. In our practice jobs both got the everyday ones right, and Claude was about twice as quick.

## More it can do

- **Teach it a job.** Say "watch me", do the job, say "done" and give it a name. Later, say "do" and the name. Passwords are left out, and sending, paying or deleting still asks each time.
- **Follows you, not the TV.** Fan noise is filtered out, and voices much quieter than yours are ignored. After your first three commands, eve also learns the sound of your voice on your Mac and ignores other voices (with a one-time 15 MB download from Hugging Face, or a built-in fallback until then). Louder ones are judged by their words: a chat, a phone call or a TV doesn't stop what eve is doing. If it can't tell, it keeps working and lets the AI decide. Now and then something still gets through.
- **Understands you better.** Each sentence is heard by up to three listeners on your Mac, and eve goes by what makes sense. One of them is a stronger listener that eve downloads once by itself, about 465 MB. It waits for Wi-Fi or a cable, needs 3 GB of free space, and until it's there Apple's own listeners do the job. With computer voices speaking clearly in everyday English, under 1 word in 100 came out wrong. Strong accents, noise and distance still cause more mistakes. To do without it, click your pet and untick **Better listening**: that also deletes it.
- **Lets you correct it.** If eve mishears, say "No, I said Bali" and it does it again with the right word. If it can't tell two places apart, it asks. This is new and hasn't been tried much yet.
- **Hears you over your own music.** While a song, video or game plays from your Mac's speakers, eve takes that sound out of what the microphone hears, the way video calls do. It needs about a second for that after you turn it on, and what's playing may get a little quieter while eve listens. This is new and hasn't been tried much yet.
- **Stage mode.** For when other people are talking. Click your pet and tick "Stage mode": eve then only does short commands it knows, or what starts with "Eve", and ignores everything else. It doesn't update itself while this is on.
- **Skips the clicking.** Menu commands, reminders, calendar events, notes, dark mode and renaming files are done directly. Your Mac asks once before eve may use Reminders, Calendar, Notes or your music app.
- **Plays your music straight away.** "Play music", "play my gym playlist", "play Hello by Adele on Spotify", "next song", "what song is this". Songs and playlists in your Apple Music library are played directly, without clicking around. For any other song, eve looks the name up with Apple, opens it in Apple Music, Spotify or SoundCloud and presses play. If it can't find it there, your AI takes over. In Spotify it can also play, pause and skip. SoundCloud opens in your browser, and there only songs you name work this way. Songs in Spotify and SoundCloud are new and haven't been tried much yet. While Apple Music or Spotify plays from your Mac's speakers, eve ignores the lyrics.
- **Edits video by itself.** "Cut the dead air", "make a 30 second rough cut with music", "add captions", "make a vertical version". Always a new file; the original is never changed.
- **Work in the background.** Start with "in the background" and eve works in another app without taking your mouse. Some apps can't be worked this way, and eve will tell you.
- **Use it from your phone.** Click your pet and pick "Use from my phone". Same Wi-Fi only, one phone at a time, and it turns itself off after two hours. Use it only on Wi-Fi you trust.
- **A baby dragon.** It sits by the bar and shows what eve is doing. Click it for the menu, and drag it to move it. There are five other pets to choose from, or none.

<p align="center"><img src="images/dragon.png" alt="eve's baby dragon" width="170"></p>

Most of these are new and have had little use in real apps so far.

## Install

1. Get Apple's free tools. Open Terminal, paste this, press Return, and wait until the pop-up says it has finished:

```
xcode-select --install
```

2. Build eve. It takes a few minutes, then eve opens by itself:

```
git clone https://github.com/Adam15331/eve.git
cd eve
zsh build.sh
```

3. The first time, eve shows you around: eight short screens, or press **Skip**. They stay in its menu as **How eve works**. Then allow the **microphone** when eve asks. It only listens while it's open. That is all it needs to start, and opening apps and websites never needs more. The first time you open Downloads, Desktop or Documents, your Mac may ask whether eve can look in that folder.
4. Sign in to **one** AI: [Claude Code](https://claude.com/claude-code) **or** the [ChatGPT app](https://chatgpt.com/download). You don't need both.
5. When eve says "All set! Try saying: open my downloads", try it.

Two more permissions come up **once each**, the first time a job really needs them. If you say no, eve doesn't ask again:

- **Accessibility**, so it can click and type for you.
- **Screen & System Audio Recording**, so it can find buttons that can only be seen in a picture. The Mac calls this recording, but eve only saves a picture of your screen if you ask for a screenshot.

If eve can't find a file you ask for, your Mac may ask about your **Desktop, Documents and Downloads** folders then too, once for each. The first time you ask for a note, a reminder or a calendar event, it asks about that app too.

To turn them on later, click your pet and choose **Allow control of the Mac** or **Allow seeing the screen**. macOS itself may check with you now and then about screen access. That question comes from your Mac, and eve can't switch it off.

To do both at the start instead, click your pet and choose **Set up eve**.

**Your dragon does the talking.** When eve has something to tell you, the dragon flies to the top left and says it in a speech bubble. Timers, screenshots, volume, brightness, and questions like "how much battery do I have?" are done on your Mac straight away, without asking your AI.

**Turn eve on and off by holding Shift** for about a second, by itself. Off means it stops what it's doing and stops listening. Typing capitals or Shift-clicking doesn't set it off, and it's ignored in games. eve only looks at whether that key is down, not at what you type.

After your Mac restarts, open eve once from your Applications folder. To have it ready by itself instead, click your pet and tick **Open when my Mac starts**. It then waits out of sight, with the microphone off, until you hold Shift.

To change it, click your pet. **Turn on and off with** has holding Control, holding Option or no keys, and **Choose your own keys** lets you press the ones you want, such as Control + Option + K.

**Say "stop" to stop a job.** Say it again and eve turns off.

**Click your pet for eve's menu.** It's the little dragon by the bar. While eve is working, clicks go through it, so wait until eve is done. The menu is where you use it from your phone, choose Claude or ChatGPT, set it up again, and pick another pet. If you choose **None**, right-click the bar for the menu instead.

You can stop eve at any time by pressing Esc twice, quickly, in any app. That also ends a question it is asking, or showing it a job.

When eve asks Yes or No, you can click, or press Control + Command + Y to answer with the keyboard. Tab chooses and Space presses. VoiceOver, Switch Control and Voice Control can press Yes too, while they are switched on. Other programs can't.

**eve updates itself.** It checks this page every minute. A new version is built quietly in the background, which takes a minute or two, and eve changes over as soon as it isn't in use. If its bar is open, it waits for a short pause. It never does this in the middle of a job, and it waits while you play a game or use Low Power Mode. The permissions stay on. If a new version doesn't build or won't open, the old one stays. To check now, click your pet and choose **Check for updates**. To turn this off, untick **Update by itself** there.

- Each version is signed by the maker, and eve refuses one that isn't. You are still trusting the maker's updates, so turn this off if you'd rather read the code first.
- If you change the code, your copy never updates itself. Neither does one that couldn't make its own signing key. The build tells you if either is so.
- An eve from before 29 December 2026 needs one last update by hand: run `git pull` and `zsh build.sh` in its folder. If macOS asks for the permissions then, that is the last time.

The first build makes a signing key that stays on your Mac, in `Library/Application Support/eve-signing` in your home folder. It is how macOS knows an update is still eve. Keep that folder private, and don't copy it to anyone.

## If something goes wrong

- **The build stops.** It says why in one sentence. Do what it says, then run `zsh build.sh` again. With an older Xcode, run `xcode-select --install` too: the installer uses the newest Apple compiler it finds.
- **eve is switched on in System Settings but still asks.** This can happen once after updating an older eve. Switch it off and on again there, then reopen eve.
- **It says Claude is too old.** Press **Update**, or run `claude update` in Terminal. You don't need to change to ChatGPT.
- **It asks you to sign in.** Press the sign-in button and finish on the page that opens.
- **Holding Shift does nothing.** eve has to be open: open it from your Applications folder. It opens itself again after a crash, but not after you choose **Quit eve**. In a game, Shift is left to the game.
- **It can't hear you.** Check that eve is on in System Settings, Privacy & Security, Microphone. You can also type.
- **It mishears a short word.** A very short word said alone, like "pause" or "mute", can come out wrong. Say a bit more, like "pause the music". To stop eve without talking, hold Shift for about a second or press Esc twice.
- **"Open my downloads" works, but bigger jobs don't.** Downloads needs no AI, so check your AI's sign-in and your internet.

## If an AI is helping you install this

You can give this page's link to an AI and ask it to help. Notes for that AI:

- **You are finished when** eve is open, the microphone is allowed, one AI is signed in, and "open my downloads" opens the Downloads folder. The Mac may ask for access to that folder first, and the person answers that. Accessibility and screen access come later, when a job needs them. Don't send the person to switch them on first.
- **Before you finish, tell the person how to turn eve on and off, and about the menu,** because they're easy to miss: "Hold Shift for about a second to turn eve on, and again to turn it off. You can change that to any keys you like in its menu. Click the … on eve's bar at the top of your screen to see everything else it can do, like using it from your phone or teaching it a job. Say 'stop' or press Esc twice to stop it."
- Check first: Apple chip, macOS 26 or newer, and Apple's command line tools. `build.sh` checks these too. If it stops, pass on its reason and fix that; don't change the source.
- Ask which AI the person already uses, Claude or ChatGPT, and set up only that one. It uses their own plan.
- If Claude is too old or signed out, update it (`claude update`) or have the person sign in. Don't tell them to switch to ChatGPT.
- The person turns on the permissions and signs in themselves. Tell them where to look, then wait. Never ask for their password or a code.
- eve updates itself, so don't set up anything for that. Rebuilding by hand keeps the permissions too, as long as the `eve-signing` folder in Library/Application Support is left alone. Never copy, share or upload that folder.

## How fast it is

Measured on an M4 MacBook Air with pretend app windows, not real apps. The time starts once eve has your words. When you speak, it first waits up to about a second to be sure you have finished.

| | First move |
|---|---|
| Opening apps and pages, volume, scrolling, tabs, sums, dates, units, directions | Almost at once, no AI |
| A job it has done before | Repeated from memory, no AI unless something changed |
| Everything else, with Claude Sonnet | About 1.1 s |

That is the first move. Finishing a whole job takes longer, depending on how many steps it has.

## Privacy

- When a job needs the AI, your words and what's on your screen are sent to your own Claude or ChatGPT, so to Anthropic or OpenAI. Usually that is the words and buttons in the window you are using.
- When those aren't enough, eve sends a picture. It shows **the whole screen** that window is on, with anything else that is open there. Password managers eve knows are left out. For a job in the background, it shows only the window eve is working in.
- eve gets a head start. When you seem to have finished talking, your words and what's on your screen may already go to the AI, before eve is sure. If you carry on, it drops that and starts again, but the first part has been sent.
- Simple things like "open my downloads" are done without the AI. A short note of what you said and what eve did goes along with your next request to the AI.
- When you ask for a song or artist by name, that name is sent to Apple's public song search to find it, even if the song is in your own library. It goes in the short silence after you speak, before eve is sure you have finished. If you carry on, the first part has been sent. eve adds only your Mac's region, such as "US". Like any app's request, it also shows Apple your internet address, your language, and the versions of eve and macOS. If eve then opens the song in Spotify or SoundCloud, they get its name too. "Play music" and playlists aren't looked up. eve doesn't keep these lookups.
- eve doesn't save pictures or video of your screen, unless you ask for a screenshot.
- These are saved on your Mac:
  - Jobs you taught it, with the button names and the words you typed. If one gets stuck, its steps go to your AI.
  - Jobs it has done before. Your words and the button names are scrambled. App names and web addresses are not.
  - Your last 20 video edits, with file names and any titles you added, so "undo that" works.
  - A small voice print of your voice (numbers only, never audio), so eve can ignore other people.
- Say "forget everything you've learned" to clear both kinds of jobs. It doesn't clear the video edits, your voice print, or your settings.
- While phone control is on, a picture of your screen goes to your phone over your own Wi-Fi.
- To look for updates, eve asks GitHub once a minute whether this page has changed. It sends nothing about you.
- Your voice is turned into words on your Mac. The sound is never sent anywhere.
- The stronger listener (about 465 MB) and voice-matching model (about 15 MB) are downloaded once from Hugging Face. Like any download, that shows them your internet address. Nothing about you or what you say is sent.
- When you correct a misheard word, eve keeps that pair of words on your Mac, up to 60 of them. "Forget everything you've learned" clears them.
- Finding pages from your browser history is off until you turn it on. The history is never sent anywhere.

## Safety

eve is built not to type passwords or card numbers, or answer "I'm not a robot". It asks before spending money or deleting something for good, even if you asked for that. On a website it also asks before any delete, unless the page or your words show that it goes to a bin, such as mail or files. Your Yes covers the site's own "Are you sure?" box too, unless that box says it can't be undone.

In a terminal, it asks before commands that can delete, publish or change something. A few milder ones, like "git push", run without asking if you asked for them yourself.

No filter catches everything. It can still make mistakes, so keep an eye on it. Press Esc twice to stop it.

## Licence

MIT: use it, change it and share it. eve is not made by, or connected to, Anthropic or OpenAI.

The stronger listener is [Parakeet TDT 0.6B v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) by NVIDIA, [made ready for Macs by FluidInference](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The voice-matching model is WeSpeaker ResNet34, [made ready for Macs by FluidInference](https://huggingface.co/FluidInference/speaker-diarization-coreml), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Neither is part of this code.
