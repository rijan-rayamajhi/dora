# Helping with Dora

Thank you for looking in. Reports, ideas, words and code are all welcome, and first-timers too.

## Without writing code

- **She misheard you?** Open an [issue](https://github.com/rijan-rayamajhi/dora/issues/new/choose) with what you said, what she heard, the language and the microphone.
- **An idea?** Say what you would like to tell her and what should happen.
- **A security problem?** Please report it [privately](SECURITY.md).

Leave private things out of issues: names, addresses, and lines of her log that show what was said at home.

## Setting up

You need a Mac with an Apple chip, macOS 26 or later, Xcode 26 or later, and [Claude Code](https://code.claude.com/docs/en/setup), signed in.

```sh
git clone https://github.com/rijan-rayamajhi/dora.git
cd dora
./install.sh
```

The first run builds the voice engine and downloads about 2.5 GB. Later runs are much faster. The script builds a test copy, runs the checks on it, and installs Dora in `~/Applications` only if they pass.

**macOS asks for the permissions again after every build?** Without a developer certificate the app has no lasting identity. If you have one (a free Apple ID in Xcode is enough), make a file `Local.xcconfig` next to `Edith.xcconfig`; Git ignores it:

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = YOURTEAMID
```

**Why does so much say "Edith"?** That was her first name. The project, her folder and the app's id keep it, because changing them would cost people her memory and permissions. Everything a user can see says Dora.

## Finding your way

[DEVELOPING.md](DEVELOPING.md) explains how each part works and why. In short, in `Edith/Sources`:

| File | What it does |
| --- | --- |
| `Ears`, `Listener`, `Wake`, `Bridge` | Hearing: her name, words, when a sentence is over |
| `Brain` | Talks to Claude Code |
| `Policy`, `Manners` | What needs a yes, and what counts as one |
| `Hands`, `Canvas`, `Pointer` | Mouse, keyboard, drawing, showing |
| `Voice`, `Feeling` | Speaking |
| `Pet`, `Bubble`, `Settings`, `Setup` | What you see |
| `Checks` | The tests |

Good places to start: names and accents that are misheard, missing yes and no words in other languages (`Manners.swift`), clearer texts, and more cases in `Checks.swift`. For something bigger, open an issue first so nobody builds the wrong thing.

## Sending a change

1. Fork the repository and make a branch.
2. Keep it to one thing, and write it in the style around it.
3. Run `./install.sh`, and try your change on a real Mac.
4. Open a pull request: what was wrong or missing, and how you tried it.

A few rules keep her safe and herself:

- **Everything she does goes through `Policy.swift`.** Something new that can delete, send, pay, install or reveal needs a question, and a check in `Checks.swift`.
- **Hearing stays on the Mac.** No sound leaves it.
- **No API keys and no paid services.** She works with the user's own Claude Code.
- **Her looks stay.** Finer fur is fine; a different creature is not.
- **Texts are short and plain.** She is "she", and talks like a friend.
- **New models and libraries** need a licence that allows sharing, and a line in [THIRD_PARTY.md](THIRD_PARTY.md).

Your contributions are under the [MIT License](LICENSE), like the rest of the code. Please be kind; the [code of conduct](CODE_OF_CONDUCT.md) says what that means here.
