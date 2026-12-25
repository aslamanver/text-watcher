#!/bin/bash
# Remove TextWatcher completely, for testing a first install again:
# the app, its permission, its log and the Gemini key.
# Works for Homebrew, install.sh and build.sh.
cd "$(dirname "$0")" || exit 1

# 1. Permission (while the app is still installed)
tccutil reset All com.textwatcher.agent

# 2. Homebrew's copy, tap, trust and download, if there are any
if command -v brew >/dev/null; then
    if brew list --cask textwatcher >/dev/null 2>&1; then
        brew uninstall --zap --cask textwatcher
    fi
    brew untrust --cask aslamanver/tap/textwatcher 2>/dev/null
    if brew tap | grep -qx "aslamanver/tap"; then brew untap aslamanver/tap; fi
    rm -f ~/Library/Caches/Homebrew/Cask/textwatcher--*.zip
    rm -f ~/Library/Caches/Homebrew/downloads/*--TextWatcher.zip
fi

# 3. The app, the tw command, the login item and the log
./install.sh --uninstall >/dev/null

# 4. The Gemini key
security delete-generic-password -s com.textwatcher >/dev/null 2>&1

# Check that it's gone
echo
LEFT=0
left() { echo "Still there: $1"; LEFT=1; }
for FILE in /Applications/TextWatcher.app ~/.local/bin/tw /opt/homebrew/bin/tw /usr/local/bin/tw; do
    [[ ! -e "$FILE" && ! -L "$FILE" ]] || left "$FILE"
done
if security find-generic-password -s com.textwatcher >/dev/null 2>&1; then left "the Gemini key"; fi
if pgrep -x textwatcher >/dev/null; then left "the running app"; fi
[[ $LEFT -eq 0 ]] && echo "TextWatcher is completely removed."
exit $LEFT
