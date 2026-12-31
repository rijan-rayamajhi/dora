<p align="center"><img src=".github/images/icon.png" width="128" alt="Dora’s icon: a fuzzy blue creature on sky blue"></p>
<h1 align="center">Dora</h1>
<p align="center">A small fuzzy helper that lives on your Mac screen.<br>Say “Hey Dora”, tell her what you need in English or Nepali, and she does it with your own apps.</p>
<p align="center"><a href="https://rijan-rayamajhi.github.io/dora/">See the website</a></p>

![Dora beside a Mac, next to the words: Say “Hey Dora.” She does it on your Mac.](.github/images/dora.png)

> **Still being built.** There is no release and no ready-made download yet. You can build her from the code, and [help is welcome](CONTRIBUTING.md).

## What she can do

- **Work in your apps** with the mouse and keyboard while you watch: open, click, type, scroll, tidy files.
- **Listen like a person:** you can pause, interrupt her, or change your mind.
- **Speak English and Nepali**, also mixed in one sentence, with a voice made on your Mac.
- **Show you** which button to press, with a glowing ring around it.
- **Draw** from an idea or a photo, line by line in Notes.
- **Hear:** name the song in the room, or tell you what a video is saying.
- **Look things up in the background** while you go on talking or working.
- **Ask first** before she deletes, pays, installs or changes privacy settings.

## Build and install

You need:

- a Mac with an Apple chip (M1 or later) and macOS 26 or later
- [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later
- [Claude Code](https://code.claude.com/docs/en/setup), signed in with your own Claude account. Dora needs no API key; what she does counts towards your plan's limits
- about 4 GB of free space besides Xcode. 16 GB of memory is best

```sh
git clone https://github.com/rijan-rayamajhi/dora.git
cd dora
./install.sh
```

The first time takes a while: it builds the voice engine and downloads her voice and her ear for Nepali (2.5 GB, once). Then Dora opens and takes you through her setup.

## Use

- **Talk:** say "Hey Dora" (turn it on in her menu), or hold Right Option.
- **Type:** click her.
- **Stop:** say "stop", or press Control+Option+Escape.
- **Menu:** right-click her, or use the paw in the menu bar. Her voice, color, size and permissions are under **Settings…**.

Try: "What's on my calendar tomorrow?", "Put the PDFs in Downloads into one folder", "Show me where to turn on dark mode".

## Please know

- **She can control your Mac.** She asks before risky steps, but she can make mistakes. Watch her at first, and keep backups.
- **What stays on your Mac:** the sound of your voice, turning speech into text, her voice, her notes and her log.
- **What goes to Claude:** the words she hears during a conversation, and whatever she reads for a task, such as text on your screen, a screenshot or a file. This goes through your own Claude account.
- **Following only your voice** is a filter, not a lock. A recording can fool it.

## Help build her

Start with [CONTRIBUTING.md](CONTRIBUTING.md). A report like "I said this, she heard that" is as useful as code. [DEVELOPING.md](DEVELOPING.md) explains how she works inside. Security problems go [here](SECURITY.md), privately.

## Removing her

Quit Dora, then move `Dora.app` from the Applications folder in your home folder, and the folder `~/Library/Application Support/Edith` (her first name), to the Trash. That folder holds her voice, notes and log.

## Licence

The code is [MIT](LICENSE). Her voice and her Nepali recogniser are other people's models for **non-commercial use only**; see [parts made by others](THIRD_PARTY.md).

Dora is an independent project. It is not made, endorsed or supported by Anthropic or Apple, and has nothing to do with the television character of the same name.
