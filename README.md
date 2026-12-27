<p align="center"><img src="images/header.png" alt="Eve. Say it. Your Mac does it. Clap twice to wake her up." width="900"></p>

# **Your Mac, by voice. Connect your own Claude or ChatGPT, and Eve clicks and types it for you.**

**Clap twice and Eve wakes up, even when it's closed.** Or just click it. Say what you want, and it happens. No chat window and hardly any reading.

- "Make a 30 second rough cut of these clips with music"
- "Put football practice in my calendar on Friday from 4 to 6"
- "Open my Watch Later and play the volcano one"
- "Remind me to call the dentist tomorrow at 5"

Everyday things happen at once, without asking an AI. For everything else, Eve connects to your own Claude or ChatGPT, which looks at the window you are using and does the job.

**Eve is new and made by one person with a lot of help from AI.** Expect rough edges, and please report them.

## What you need

- A Mac with an Apple chip and macOS 26
- [Claude Code](https://claude.com/claude-code), installed and signed in with your own Claude plan, **or** the [ChatGPT app](https://chatgpt.com/download), opened and signed in (it includes Codex). No API key is needed

Eve itself is free. Claude and ChatGPT are not part of it, and what you ask counts towards your own plan. Check Anthropic's or OpenAI's terms for how your plan may be used with other apps. With both installed, Eve uses Claude; right-click the bar and choose **Think with** to switch. In our practice jobs both got the everyday ones right, and Claude was about twice as quick.

## More it can do

- **Teach it a job.** Say "watch me", do the job, say "done" and give it a name. Later, say "do" and the name. Passwords are left out, and sending, paying or deleting still asks each time.
- **Follows you, not the TV.** Fan noise is filtered out, and voices much quieter than yours are ignored. Somebody as loud as you can still get through.
- **Skips the clicking.** Menu commands, reminders, calendar events, notes, dark mode and renaming files are done directly. Your Mac asks once before Eve may use each of those apps.
- **Opens when you clap twice** (turn it on once in the right-click menu). A small helper listens while Eve is closed, so the orange microphone dot stays on. It only measures loudness and never records.
- **Edits video by itself.** "Cut the dead air", "make a 30 second rough cut with music", "add captions", "make a vertical version". Always a new file; the original is never changed.
- **Work in the background.** Start with "in the background" and Eve works in another app without taking your mouse. Some apps can't be worked this way, and Eve will tell you.
- **Use it from your phone.** Right-click the bar and pick "Use from my phone". Same Wi-Fi only, one phone at a time, and it turns itself off after two hours. Use it only on Wi-Fi you trust.
- **A baby dragon.** It sits by the bar and shows what Eve is doing. Right-click the bar to turn it on or off.

<p align="center"><img src="images/dragon.png" alt="Eve's baby dragon" width="170"></p>

Most of these are new and have had little use in real apps so far.

## Install

1. Install Claude Code or the ChatGPT app and sign in.
2. Then:

```
git clone https://github.com/Adam15331/eve.git
cd eve
zsh build.sh
```

3. Allow Eve in System Settings, under Accessibility and Screen & System Audio Recording, so it can click and see. Your Mac may ask again after you rebuild Eve.

## If an AI is helping you install this

You can give this page's link to an AI and ask it to help. Notes for that AI:

- Check the Mac first: Apple chip, macOS 26, and Apple's command line tools (`xcode-select --install`). Say so if it doesn't fit.
- Tell the person that Eve needs to connect to their own Claude (through Claude Code) or ChatGPT (through the ChatGPT app), and that this uses their own plan. Without it, only the instant things below work.
- The person must do any sign-in, and allow Accessibility and Screen & System Audio Recording, themselves.

## How fast it is

Measured on an M4 MacBook Air with pretend app windows, not real apps. The time starts once Eve has your words. When you speak, it first waits up to about a second to be sure you have finished.

| | First move |
|---|---|
| Opening apps and pages, volume, scrolling, tabs, sums, dates, units, directions | Almost at once, no AI |
| A job it has done before | Repeated from memory, no AI unless something changed |
| Everything else, with Claude Sonnet | About 1.1 s |

That is the first move. Finishing a whole job takes longer, depending on how many steps it has.

## Privacy

- The window you are using, or a picture of it, goes to Anthropic, or to OpenAI if you chose ChatGPT, with each request that needs the AI.
- While phone control is on, a picture of your screen goes to your phone over your own Wi-Fi.
- Your voice is turned into words on your Mac. The sound is never sent anywhere.
- Finding pages from your browser history is off until you turn it on. The history is never sent anywhere.

## Safety

Eve won't type passwords or card details, or answer "I'm not a robot". It asks before spending money or deleting something for good. It can still make mistakes, so keep an eye on it. Press Esc twice to stop it.

## Licence

MIT: use it, change it and share it. Eve is not made by, or connected to, Anthropic or OpenAI.
