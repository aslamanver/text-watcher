<p align="center"><img src="icon/AppIcon.png" width="128" alt="TextWatcher icon"></p>

# TextWatcher

Fix your spelling and grammar in any Mac app. Type `.,` after your text, and TextWatcher corrects the paragraph in place.

<p align="center"><img src="icon/demo.svg" width="720" alt="Typing “i has a meeting tomorow with she.,” and TextWatcher changes it to “I have a meeting tomorrow with her.”"></p>

<p align="center"><a href="https://aslamanver.github.io/textwatcher/#video">Watch the 21-second video</a></p>

It runs in the background and uses Google's Gemini to correct the text. You need your own Gemini API key.

## Requirements

- macOS 14 or later, on an Apple silicon or Intel Mac
- A Gemini API key from [Google AI Studio](https://aistudio.google.com/apikey)

## Install

Run this in Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/aslamanver/textwatcher/main/install.sh | bash
```

Or with [Homebrew](https://brew.sh), then open TextWatcher from Applications:

```bash
brew install --cask aslamanver/tap/textwatcher
```

Then do two things, once:

1. **Allow access.** In the System Settings page that opens, switch on TextWatcher, then switch to another app. TextWatcher needs this permission to read and correct what you type.
2. **Add your key.** Click TextWatcher in Applications, choose **Open Terminal** and paste your Gemini key. No key yet? Press Return there, and the page to create one opens.

TextWatcher starts by itself each time you log in. To update it, run the install command again, or `brew upgrade` if you used Homebrew.

Use one of these commands rather than downloading the zip in a browser. The app is signed but not notarized by Apple, so macOS blocks it when it comes from a browser. The Homebrew version removes the download mark that causes this.

## Use

Type `.,` at the end of a sentence or paragraph. TextWatcher corrects the whole paragraph and removes the `.,`.

- It keeps your language, meaning and tone.
- If you keep typing before the correction arrives, it is cancelled and your text stays as it is.
- It corrects up to 1,200 characters at a time.
- If something goes wrong, a small message tells you why.

It works in most apps and websites, including Google Docs, and at the prompt in Terminal, iTerm2, Ghostty, kitty, Alacritty, WezTerm and Warp.

To pause TextWatcher, run `tw --stop`. It starts again at your next login, or when you run `tw --start`.

### In Terminal commands

`tw` opens a small text box in Terminal. Type your text, type `.,` to correct it, and press Return to finish. This is useful for commit messages:

```bash
git commit -m "$(tw)"
```

## Privacy

**Does it read everything I type?** It notices each key you press, but only to spot a dot followed by a comma. Nothing you type is saved, and nothing is sent until you type `.,`.

- When you type `.,`, TextWatcher reads that paragraph and sends it to Google's Gemini API with your own key. There is no TextWatcher server.
- When you type a dot, it may connect to Google early to save time. That connection contains no text and no key.
- In Terminal apps, it keeps the current command line in memory, including text you paste, so that it can correct it.
- With a free Gemini key, Google may use what you send to improve its products, and people may review it. Don't use it on private text. See the [Gemini API terms](https://ai.google.dev/gemini-api/terms).
- TextWatcher ignores password fields, Apple Passwords, Keychain Access, 1Password, Bitwarden and Dashlane.
- Your key is stored only in your Mac's Keychain. Your text and key are never written to the log.

## What the installer changes

| What | Where |
|---|---|
| The app | `/Applications/TextWatcher.app` |
| The `tw` command | `~/.local/bin/tw` |
| One line so that Terminal finds `tw`, only if needed | `~/.zshrc` |
| Error log | `~/Library/Logs/TextWatcher/error.log` |

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/aslamanver/textwatcher/main/install.sh | bash -s -- --uninstall
```

If you used Homebrew, run `brew uninstall --cask textwatcher` instead.

This removes the app and its files. To delete your Gemini key too:

```bash
security delete-generic-password -s com.textwatcher
```

## Problems

| Problem | Try this |
|---|---|
| Nothing happens when you type `.,` | Click TextWatcher in Applications. It tells you what is missing. |
| "Gemini did not accept your key" | Click the message and enter your key again. |
| "Gemini limit reached" | Wait a little. Free keys have a usage limit. |
| `command not found: tw` | Open a new Terminal window. |

## Build from source

You need Xcode Command Line Tools and a code signing certificate. A free Apple Development certificate works. Set `SIGN_IDENTITY` to its name, or to `-` to build without one. macOS then asks for permission again after each build.

```bash
./build.sh
```

`./build.sh --help` lists the other actions, such as `--stop`, `--status` and `--package`.
