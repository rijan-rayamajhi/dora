<p align="center"><img src=".github/images/icon.png" width="112" alt="Dora’s icon: a fuzzy blue creature on sky blue"></p>
<h1 align="center">Dora</h1>
<p align="center">A small fuzzy helper that lives on your Mac.<br>Say “Hey Dora” in English or Nepali, and she does it with your own apps.</p>
<p align="center"><a href="https://rijan-rayamajhi.github.io/dora/"><b>Website</b></a> · <a href="#install">Install</a> · <a href="CONTRIBUTING.md">Help build her</a></p>

[![Dora beside a Mac, next to the words: Say “Hey Dora.” She does it on your Mac.](.github/images/dora.png)](https://rijan-rayamajhi.github.io/dora/)

> [!NOTE]
> Dora is still being built. There is no ready-made download yet, so you build her from the code.

## What she can do

- **Use your apps** with the mouse and keyboard, while you watch
- **Show you** the right button with a glowing ring
- **Draw** in Notes, from an idea or a photo
- **Name the song** in the room, or tell you what a video says
- **Look things up** in the background while you go on working
- **Ask first** before she deletes, pays or installs

## Install

You need a Mac with an Apple chip, macOS 26 or later, [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later, [Claude Code](https://code.claude.com/docs/en/setup) signed in with your own account, and about 4 GB of free space.

```sh
git clone https://github.com/rijan-rayamajhi/dora.git
cd dora
./install.sh
```

The first time takes a while, because it downloads 2.5 GB. Then Dora opens and guides you through her setup. She needs no API key; what she does counts towards your Claude plan.

## Use

| To… | Do this |
| --- | --- |
| Talk | Say “Hey Dora” (turn it on in her menu), or hold Right Option (or Control+Option+Space) |
| Type | Click her |
| Stop | Say “stop”, or press Control+Option+Escape |
| Open her menu | Right-click her, or use the paw in the menu bar |

Try “What’s on my calendar tomorrow?” or “Put the PDFs in Downloads into one folder”.

## Safety and privacy

- **She controls a real Mac and can make mistakes.** Watch her at first, and keep backups.
- **Stays on your Mac:** the sound of your voice, her voice, her notes and her log.
- **Goes to Claude, through your own account:** your words, and what a task needs, such as text on your screen, a screenshot or a file.
- **Song names** are looked up by the Mac’s own Shazam, at Apple.
- **Following only your voice** is a filter, not a lock. A recording can fool it.

<details>
<summary>How to remove her</summary>

Quit Dora. Then move `~/Applications/Dora.app` and the folder `~/Library/Application Support/Edith` (her first name) to the Trash. That folder holds her voice, notes and log.

</details>

## More

- [Help build her](CONTRIBUTING.md): “I said this, she heard that” is as useful as code
- [How she works inside](DEVELOPING.md)
- [Report a security problem](SECURITY.md), privately

## Licence

The code is [MIT](LICENSE). Her voice and her Nepali recogniser are other people’s models, for **non-commercial use only**; see [parts made by others](THIRD_PARTY.md).

Dora is an independent project. It is not made, endorsed or supported by Anthropic or Apple, and has nothing to do with the television character of the same name.
