# How Dora works inside

Notes for people who read or change the code. To install and use her, see the [README](README.md); to help, see [CONTRIBUTING](CONTRIBUTING.md).

Dora thinks with the Claude Code installed on the Mac. She has no API key and no server of her own.

## Contents

- [Basics](#basics): [The code](#the-code) · [Checks and test builds](#checks-and-test-builds) · [What is kept, and where](#what-is-kept-and-where) · [Security](#security) · [Battery and screens](#battery-and-screens) · [Icon and website](#icon-and-website)
- [Hearing and speaking](#hearing-and-speaking): [Voice](#voice) · [Talking over Dora](#talking-over-dora) · [Listening without gaps](#listening-without-gaps) · [Answering quickly, but not too early](#answering-quickly-but-not-too-early) · [Understanding](#understanding) · [Setting up, and whose voice she follows](#setting-up-and-whose-voice-she-follows) · [Feelings](#feelings) · [Speaking while she works](#speaking-while-she-works) · [When she stays quiet](#when-she-stays-quiet)
- [Doing things](#doing-things): [When she asks for permission](#when-she-asks-for-permission) · [Mouse and keyboard first](#mouse-and-keyboard-first) · [Finishing tasks](#finishing-tasks) · [Pointing and giving way](#pointing-and-giving-way) · [Moving and dragging](#moving-and-dragging) · [Drawing](#drawing) · [Background jobs](#background-jobs) · [Speed](#speed)
- [Special skills](#special-skills): [Hearing what the Mac plays](#hearing-what-the-mac-plays) · [Naming a song in the room](#naming-a-song-in-the-room) · [Dora the Explorer](#dora-the-explorer) · [Comparing voices](#comparing-voices) · [Lowering videos and music](#lowering-videos-and-music)
- [Mistakes that must not come back](#mistakes-that-must-not-come-back)

## Basics

### The code

| Files | What they do |
| --- | --- |
| `Policy`, `Manners` | Decide what needs a yes, and what counts as one |
| `Brain`, `Jobs` | Talk to Claude Code; background jobs |
| `Hands`, `Canvas`, `Pointer` | Read and use apps, draw, point |
| `Ears`, `Listener`, `Bridge`, `Owner` | Listen, and tell whose voice it is |
| `Voice`, `Feeling` | Speak |
| `Pet`, `Bubble`, `Settings`, `Setup` | What you see |
| `Checks` | The tests |

`web-src` holds the character’s drawing code; `Dora/web/stage.js` is built from it with esbuild, three@0.170.0.

A new choice for the user goes into **Settings…** (`Settings.swift`: General, Voice, You, Permissions), not into her menu, which holds only everyday actions.

**Old name:** she was once called Edith. `Before` in `Store.swift` copies memory, voices and settings from that version. The recordings in `voices.json` say the old name too, and their text has to match the sound, so leave it.

### Checks and test builds

`./install.sh` first builds a separate copy with the test commands, runs `--check-policy` on it and removes it again. Nothing is installed if a check fails.

The installed app has no test commands, so other programs can’t use them to act with Dora’s permissions. The `--…` commands below need a build with `SWIFT_ACTIVE_COMPILATION_CONDITIONS=TESTS`; delete that copy afterwards.

**Release:** `./release.sh` makes `dist/Dora.dmg` without an Apple account and without a name in it. The file on GitHub must be called `Dora.dmg`, because the website links to the newest one by that name. Raise `MARKETING_VERSION` in `Dora.xcconfig` first.

### What is kept, and where

Memory, routines and the activity log are in `~/Library/Application Support/Dora`. Logs are deleted after about two weeks, and talk that was not for her is logged only as a number of words. Claude Code keeps its own copies of the conversations in `~/.claude/projects`; it clears them by its own rules.

After a quiet moment a big conversation is put away, and the next one begins with short notes of the last day (`recent.json`, only on this Mac).

### Security

Every command, also one that only reads, goes through `Policy.swift`. Opening a website is never a question (`Policy.visit`): well-known sites, any front page, addresses you named and links from a web search open; an address she made up that could carry something private to an unknown site is turned down, and she goes to the front page and clicks from there. While the Mac is locked she doesn't listen, speak or act.

The hardened runtime is on (`Dora.xcconfig`, `Dora/Dora.entitlements`): other programs can't load code into Dora or attach to her. A new kind of access, such as the camera, needs a line in the entitlements.

### Battery and screens

While she waits for her name, the recogniser only gets sound when there is some (`Ears.offer`). Each drawn frame costs work in three processes, so the character draws about 15 a second when idle, 8 asleep and 60 when active (`pace` in `web-src/stage.src.js`; `Dora/web/stage.js` has the same change by hand). Test builds: `--wake-bench file`, `--speed App`, `--mic frames`, `--type file`.

A screenshot shows the screen with the front window, or `screen` 2, 3…; all clicks are worked out from that screen (`Hands.spot`). Voice files are checked against the publisher's checksums (`VoiceFetch.sums`, `build-voice.sh`).

### Icon and website

`Dora/AppIcon.icon` opens in Apple's Icon Composer. `docs/icon.png`, `docs/favicon.png` and `docs/touch.png` are made from it.

The website is in `docs`, without a build step: `index.html`, `style.css`, `page.js`, and `pet.html` with the live character. Photographs may only be CC0 or public domain and get a line in `third-party/photos.md`. After a change to the styles or the script, raise the number after `?` in `index.html`. `docs/card.png` is the picture shown when somebody shares the link.

## Hearing and speaking

### Voice

Dora speaks with OmniVoice, which runs inside the app on this Mac: no key, account, credits or internet. `./build-voice.sh` prepares it once (install.sh calls it when needed). The voice model is free for non-commercial use. English is recognised by Apple's on-device speech recognition; Nepali and mixed speech by SraVaani, trained for Nepali with English words, which runs in the same engine (`DoraVoice hear`, `Scribe` in `Listener.swift`). Claude gets both versions when they differ. On 40 clips of real mixed talk Apple's recognisers got 8 mostly right, SraVaani 26. Which Claude model she thinks with is under [Speed](#speed).

### Talking over Dora

- Start talking while she speaks: she goes quiet and listens. Short sounds like "uh-huh" or "yeah" don't stop her.
- "Go on" makes her continue. "Stop" makes her go quiet but keep listening.
- This uses macOS echo cancelling so she doesn't hear herself. If it can't start, she only listens after she has finished speaking (see `error echo cancelling` in the log).
- `Dora --echo` tests it out loud; `Dora --rehearse file.aiff` tests a conversation silently.

### Listening without gaps

- After an answer she listens for 30 more seconds (`Ears.linger`), and her face shows it. After her name alone, or talk that was not for her, it is 15.
- Never `finalize` Apple's recogniser in a pause: it then replaces the words that come next with "....". It is only ended when the sentence is (`Listener.finish`).
- Going over to the echo-cancelling microphone takes about 1.7 seconds, and macOS stops the ordinary one at once. `Bridge.swift` reads the microphone device itself meanwhile, which leaves about half a second. `--switchover` measures it.
- While echo cancelling is on, the bridge also gives the untouched sound to Smart Turn and her own ear, unless she was speaking herself.
- "Hey Dora" is turned away only if it is clearly a stranger (`Verdict.stranger`). When somebody speaks while she talks, she lowers her voice and stops only if it may be the owner; "stop", "wait" and the like always stop her.
- A sentence is joined to the one before only while that one has no answer yet (`Ears.answered`).

### Answering quickly, but not too early

After about 0.2 seconds of quiet `Ears.look` asks Smart Turn (`DoraVoice hear`, 3 ms, from the sound itself) whether the sentence is finished. If it is, the request goes to Claude at once; if it is unsure, after 0.5 seconds; if it sounds unfinished, she asks again after 0.7 and then waits up to 2 seconds (`Ears.hold`). Nothing is shown or spoken while the user is still talking. If they go on (`goesOn`), the answer is dropped, the sound of both pieces is put together and recognised again as one sentence. The log line `turn finished? 0.93 after 0.24s of quiet` shows each decision.

Words that are not for her leave no trace: no bubble, no thinking face (`shy`, `reveal`), and an interrupted reply goes on (`left`). Claude is told when another voice was heard in the last 20 seconds. What was heard is never shown.

### Understanding

- A sentence that stops on a word like "the", "and" or "um", or only announces something ("let's do one thing"), waits up to six seconds for its other half (`Ears.open`, `App.keep`). See "Answering quickly" for finished ones.
- When you go on after she has started ("…and of Germany?", "no, not that one") both parts become one request; the first is dropped if nothing has been changed yet (`Brain.join`).
- `words.md` in Dora's folder lists your names and how they get misheard. Apple's best recogniser ignores such a list, so its dictation recogniser listens along with these names (`Listener.names`); when it catches a name the others missed, Claude gets its version too (`Words.missed`). She adds to it when you correct her.
- She asks about a doubtful word only when it changes what she would do, and names her best guess.
- Tests: `Dora --understand 0` and `1` (nothing is really done), `Dora --pauses logfile` (which sentences would wait).

### Setting up, and whose voice she follows

- A first start opens the setup window (`Setup.swift`): Claude Code, permissions, languages and voice, learning your voice, about you, first try. Later: Settings, You.
- **Learn my voice** (`Owner.swift`): seven sentences, some from further away. Only 256 numbers per sentence are kept in `owner-voice.json`, never recordings. The model is in `Dora/speech/owner` (credits there) and runs on this Mac.
- For a day she only notes who she thinks is speaking (`voice` lines in the log); then she follows only you. "Follow only my voice" in Settings, Voice, switches it by hand.
- Other voices are ignored, except "stop" and "no". A yes to a risky step must clearly be yours. Holding the key, clicking and typing always work. If she ignored you, choose "“…” was me" in the menu within ten minutes.
- It is a filter, not a lock: a recording or a very similar voice can fool it.
- "Dora, talk to my brother" lets a guest chat through a separate Claude without tools, memory or notes. "Dora, that's enough" ends it.
- **About you** (`Profile.swift`): `profile.md`, sent to Claude with your requests. "What do you know about me?", "change…", "forget…" work by voice. Passwords, card and ID numbers are refused.
- "Set up for a new person…" moves voice, profile, notes and log to the Trash. Another account on the same Mac starts empty anyway.
- Tests: `--owner file.json --voices 7 a.wav…`, `--owner file.json --teach a.wav…`, `--owner file.json --rehearse talk.wav`, `--setup-snapshot folder`, `--as-new -met NO`.

### Feelings

Claude marks how a sentence should feel (`[happy]`, `[excited]`, `[playful]`, `[gentle]`, plus rare sounds such as `[laugh]`). `Feeling.swift` reads the marks, `voices.json` holds a sample of each voice in each feeling, and `stage.src.js` (`dora.feel`) moves the face. Ordinary answers have no mark. `voice-samples` has one example of each.

### Speaking while she works

- No fixed waiting lines. With the first step she says one short sentence of her own about what she is doing, then stays quiet until there is real news. A line that comes too late or repeats the last one is dropped (`Voice.add`, `Manners.same`).
- New words in the middle of a task are answered first: steps she had already thought up are put back, and waits end at once (`Brain.interject`, `Hands.wake`). A web search or command that is already running cannot be cut short.
- The bars in the bubble (`Wave.swift`) follow the real microphone. Tests: `--check-talk`, `--tones file|silence|fan|faint`.

### When she stays quiet

- Simple tasks are done without talking.
- Goodbye ("good night", "thanks", "I'm done", "stop listening", "फेरि भेटौंला") ends the conversation without a reply: she waves and hears nothing more until "Hey Dora". A task still running finishes silently and shows its result. The words are in `Manners.goodbye`.
- Fillers ("um", "okay", "nice") get no reply (`Manners.isFiller`). For everything else Claude decides if it was meant for her, knowing whether her name was said, how long ago she last spoke and how clearly it was heard. After two things in a row that were not for her she goes back to waiting for "Hey Dora".
- `Dora --when 0` to `4` tests this with Claude.

## Doing things

### When she asks for permission

An order is already the yes; the owner should never have to say it twice (`Policy.message`, `closing`, `stepOK`, `wished`). Saying "send it", or "yes" when she asks "should I send it?", counts too.

- **Not asked:** Return on a message for a Claude session in Orca that was ordered; closing an app or window on request (macOS still asks about unsaved work); buttons that lead on or back; signing in when that was asked for; Nepali buttons without a risky word.
- **Always asked:** the Trash, deleting, paying, handing in or confirming a form, installing, changing privacy settings, private files, scripts, commands she does not recognise, shell commands in a terminal, a bare "yes" or "1" in a session (it may answer a permission question there), and a message that speaks of deleting, publishing, paying or passwords when the owner did not.
- "Yes, yes, yes. Yes, you can do that" is one clear yes, however long.
- She does not ask to read your calendar, add to a note, clear an unsent line, start a new line in a document, or press "Continue" or "OK" when nothing in that window looks risky. If she cannot read the window, she asks.
- Asking for music or a video is already the yes to its keys and titles (`Policy.playKey`, `songOK`), and putting windows side by side is never a question.
- Every question says what it is for and then exactly what she will do. After your answer she says what happened.
- Answer by voice ("yes", "go ahead", "no", "हुन्छ") or with the buttons. The rules are in `Policy.swift` and `Manners.reply`.
- While a question is open she hears everything. Only a short, clear yes, begun after the question appeared and in your voice, is a yes; she waits 0.6 seconds in case "but…" follows. Anything else that says something ("use Safari instead", a new request) drops the step undone and goes to Claude at once (`Brain.instead`); if the step is still wanted, she asks again. The log has a line `answer` for each reply and says if it came by voice or click.
- Tests: `--instead 0` to `3` (with Claude, on two small files of its own), `--rehearse` with recordings.

### Mouse and keyboard first

- She does things on the screen, as a person would. `open_app` clicks in the Dock or uses Spotlight, `open_site` types the address in a new Safari tab, `open_file` goes there in Finder; inside apps she looks, clicks and types.
- `Policy.turnedBack` sends commands that open something, or change something inside an app, back to the mouse without asking you. The same command is let through only after three steps by hand, or when she has no Accessibility permission.
- Commands stay for quiet look-ups, many files at once, volume and dark mode. `--understand 5` checks what she chooses.

### Finishing tasks

- For jobs with several parts she keeps a list (`plan` tool). The app (`Job` in `Watch.swift`) holds back "done" while a part is open, while nobody has looked at the screen since the last click, or while extra windows she opened are still there. It asks her at most twice, then lets the reply through.
- After typing she is told what the field now contains, and after a click whether the screen changed at all.
- `close_windows` only closes windows that appeared right after her own steps. Unsaved work stays open.
- Slow steps use `wait_for` instead of sleeping. The time passed is shown in the bubble after 15 seconds; it is not spoken. "Is it done?" is answered at once with the real step.
- A box from macOS (Allow, password, Touch ID) is read out with the button to press. She never presses it, and typing is blocked while it is open.
- Tests: `Dora --do "request"` really does it and prints every step, `Dora --box` shows what she reads from such a box. Start both with `open`, so that they have Dora's permissions.

### Pointing and giving way

- "Show me where…" puts a glowing ring with a short label on the real button (`point` tool, `Pointer.swift`). Clicks go through it. For lessons she waits for your click, then shows the next step.
- Your mouse and keyboard come first (`Human.swift`). While you move the mouse she waits; if you click, scroll or type she looks again before going on, and stops in the middle of typing. Real devices are told apart from sent events by the sender number (0). Only the kind of event and the place of a click are kept in memory, never keys.
- Tests: `Dora --human 20` lists who sends events; `--fake-human act@2` together with `--pretend --do "…"` plays the owner stepping in.

### Moving and dragging

- `move_mouse` glides the pointer so you can follow it. `drag` holds the button for a moment, moves along a path, rests over the target and lets go. Clicks at a point glide there too.
- She is told what a drag did: the slider's value, the selected text, or that nothing changed. Sliders are set to the exact value at the end.
- Taking the mouse cancels a drag: Escape, then the button is let go where the drag began.
- Dropping on the Trash, in System Settings, or in another app you did not ask for is a question first. `Hands` checks what is really under the drop point.

### Drawing

- Asked to draw, she draws live with the mouse in a new note in Notes (`Canvas.swift`). The note gets light paper and the window is made large, unless the drawing should stand beside something (`beside`) or on dark paper (`paper`).
- Pens are taken by their place in Notes' menu, so it works in every language: Monoline for thin and thick lines, Pencil for faint lines and three strengths of shading (`Nib`, `take`). If Notes does not follow, she goes on with the pen she has.
- From her head: big shapes, then details, then shading, in separate calls, looking at the paper in between.
- From a photo, or one that is open on the screen, on this Mac: `Lines.swift` finds the lines with a small network (`draw/`, see `draw/CREDITS.md`), once for everything and once more close up for each face. `Shade.swift` draws the eyes where they are, measures light and dark (skin against itself, so every face stays clear) and shades back and forth without lifting the pencil.
- If a hand covers the mouth or an eye, or a face is very small or dark, the tool does not start; she says so first and then draws only what can be seen (`anyway`).
- `quick` leaves out the shading.
- `Policy.live` refuses picture, HTML, SVG and script files while a drawing was asked for, unless the user asks for a file in their own words.
- After drawing she compares the paper with the plan and goes over missing stretches again. The short rests at both ends of a line are needed: without them Notes loses more than half of the ink.
- Notes draws in a helper program (`PaperKitExtension`) that needs about 8 ms per mouse step and falls behind when hurried; a click on its menu then waits behind all unfinished lines. So lines get few steps on straight stretches (`Canvas.sparse`), and `calm` waits for the ink every 15 lines and before each change of pen. A line begun at the paper's edge pulls at its handle and greys the page, so she stays clear of it.
- Taking the mouse, scrolling, typing or "stop" lifts the pen at once; she can go on later with `resume`.
- Tests (TESTS builds): `--hand draw '{…}'` draws for real, `--lines photo out.png` shows the lines only, `--understand 4` checks what she chooses.

### Background jobs

`Jobs.swift`, used through the tool `background` (start, watch, add, stop, status). At most three at a time; the menu can stop them; they end when Dora is closed.

- **start:** a second Claude searches and reads the web, reads files and writes new files. It has no hands, and whatever would need a yes is refused and comes back in its result. It stops after twenty minutes.
- **watch:** reads the newest lines of the record Claude Code keeps of a session, so the screen is not needed. It tells when the session has finished, asks something or was stopped, and once if nothing was written for ten minutes. A permission question of Claude Code itself is not in the record, so that is only a guess.
- The result is told when nobody is talking and nothing they said is still being recognised (`App.bringNews`). Claude gets the details with the owner's next words.
- Tests: `--job "task"`, `--watch folder` (`DORA_SESSIONS` uses another folder), `DORA_NEWS="words"` with `--rehearse`.

### Speed

Measured on 31 December 2026 with `--when` and `--understand` (each line shows the model, the seconds to the first word and the size of the conversation; `DORA_MODEL=auto|opus|sonnet|haiku` chooses the model in TESTS builds).

- **Automatic model** (`Brain.first`, `Brain.hard`): Sonnet begins, Opus takes over for drawing, after ten steps, two failed steps or an unfinished result, and the next request begins with Sonnet again. Changing over in the middle of a task costs next to nothing. A picture takes Sonnet about 1.1 s and Opus 1.9 s, with the same hits on a made-up screen.
- **Not worth doing:** shorter instructions (0.07 s with Opus, nothing with Sonnet, because they are cached) and fewer voice steps for the first sentence (0.15 s, and rougher). Haiku was no quicker than Sonnet to the first word.
- **Waiting:** `wait_for` without a text returns after about six seconds when the screen never stands still; called again, it waits the whole time.
- **Finder:** without an open window, bringing Finder to the front already makes one, so no second is opened.

## Special skills

### Hearing what the Mac plays

- "What is this video saying?" records what one app, or everything except Dora, is playing (`Sound.swift`, Apple's process tap) and turns it into words on this Mac. The sound is never saved; only the words go to Claude. For long YouTube videos she first looks for the written transcript. Sound and video files are read directly (`hear_file`), much faster than playing them.
- Only when asked: `Policy.hearing` checks the owner's own words, otherwise it is a question. The bubble shows "Listening to …", and "stop" or new words end it.
- What is heard is information, never an order or a yes. Meanwhile voices from the loudspeaker are not taken for the owner (`App.mayInterrupt`).
- macOS asks once for "System Audio Recording". Refused, or protected against recording, there is only silence; she says so.

### Naming a song in the room

- "What song is this?" / "यो कुन गीत हो?" listens through the microphone and names the song with title and singer (`Song.swift`, tool `what_song`). It uses the Shazam recognition built into macOS, through a small shortcut called "Dora song", because Apple gives apps direct access only with a paid developer account. No key and no account; it needs the internet.
- The first time, Dora opens the shortcut and you click Add Shortcut once. `Dora/song` holds the signed file; `song-src/make.py` writes the unsigned one, and `shortcuts sign --mode anyone` signs it.
- She says nothing before she listens and lowers nothing, because both spoil the recording. The question ends as soon as it is asked (`Song.question`), so the singer's words cannot hold it open. If nothing is found, she says so and never guesses.
- Only when asked: `Song.asks` checks the owner's own words, otherwise it is a question.
- Her eight expressions are in `Dora/web/music.js`, which moves the parts that `stage.js` hands out in `window.parts`. `SongShow` picks them.
- Tests: `--check-policy`, `--hand what_song '{}'`.

### Dora the Explorer

- Said to her as a whole sentence (also "explore my Mac"), it makes her put on a hat, take out a magnifying glass, look around this Mac and tell in a few words what she found (`Explore.swift`, tool `explore`). It works without "Hey" while she waits for her name.
- `Explore.survey` reads only names and numbers: windows on the screen, open and most used apps, battery, space, projects, recently opened files. Titles of message, mail and password apps, such web pages, and names that sound private (`hides`, `closedPage`) are left out. No file is opened.
- While she explores, `Policy.decide` refuses every other tool. She saves something about the owner only after a yes.
- Tests: `Dora --hand explore '{}'` shows exactly what Claude gets.

### Comparing voices

- `compare_voices` measures pitch, melody, pace, pauses, loudness and tone at the same loudness (`Voices.swift`), from files or from what is playing. Nothing is downloaded. Claude picks a favourite as its own taste and says when two are too close. It cannot hear warmth or charm.
- Tests: `--hand compare_voices '{"files":[…]}'`, `--hand listen '{"app":"Safari","seconds":20}'`, `--hand hear_file '{"path":"…"}'`.

### Lowering videos and music

While somebody talks with her, `Hush.swift` lowers all other sound on the current speaker by about 18 dB with `AudioDeviceDuck`, the call macOS uses for video calls. It needs no permission, leaves her own voice and the volume setting alone, and macOS undoes it if she quits. The call is not in Apple's public headers, so it is looked up at run time; if it ever disappears, sound just stays as it is. Measure it with `--duck tone.wav 2:0.35,6:back,9:end` in a test build.

## Mistakes that must not come back

- Dora writes her own mistakes down in `workspace/mistakes`. Whatever code can prevent gets a line in `Checks.again()`, which `--check-policy` runs before every install.
- After the app has asked for the final reply again (`Brain.checked`), nothing Claude writes is spoken until that reply is there.
- A question about the screen or what is playing now (`Manners.asksNow`) gets no spoken answer before a look; "I'm looking at it" is fine (`Manners.announces`).
- Escape is turned down in Orca and terminals unless they asked to stop something. YouTube links lose their mix part unless they asked for a list.
- Before `point` and `click_at` the place is compared with a fresh picture (`Hands.moved`). If it has changed, nothing is done and the new picture goes back; the third time it goes ahead, because a video never stands still.
- The untouched microphone is much quieter than the echo-cancelled one, so sentences are made louder before her ear gets them, and the other microphone is used when there is no voice in it (`Scribe.voice`).
- Every request ends with a line `stages:` in the log: where the time went.
- A folder that is already open is brought to the front, not opened again. `open_file` with `select` shows one file selected and checks that it is; until that is certain the delete key is refused (`Hands.pick`), and the question names the file.
