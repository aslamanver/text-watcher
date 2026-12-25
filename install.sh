#!/bin/bash
# Download TextWatcher.app and install it. Run it again to update.
# To remove it: ./install.sh --uninstall
# To test another zip: ./install.sh file:///path/to/TextWatcher.zip
set -euo pipefail

REPO="aslamanver/text-watcher"  # GitHub owner/name
URL="${1:-https://github.com/$REPO/releases/latest/download/TextWatcher.zip}"

LABEL="com.textwatcher.agent"  # The app's ID and its login item
MIN_MACOS=14  # Oldest macOS that can run the app

APP="/Applications/TextWatcher.app"
BIN="$APP/Contents/MacOS/textwatcher"

BIN_DIR="$HOME/.local/bin"
BOX="$BIN_DIR/tw"

# Lets Terminal find tw. Added only when needed, and removed by --uninstall.
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
PATH_LINE='export PATH="$HOME/.local/bin:$PATH"  # TextWatcher'

OLD_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"  # From older versions

LOG_DIR="$HOME/Library/Logs/TextWatcher"
DOMAIN="gui/$(id -u)"

fail() {
    echo "$1" >&2
    exit 1
}

app_id() {
    plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true
}

# For installing and removing
check_basics() {
    [[ "$(uname -s)" == Darwin ]] || fail "TextWatcher requires macOS."
    [[ "$(id -u)" -ne 0 ]] || fail "Run this without sudo."
    [[ ! -e "$APP" || "$(app_id "$APP")" == "$LABEL" ]] || fail "Another app already exists at $APP"
}

check_mac() {
    [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge "$MIN_MACOS" ]] ||
        fail "TextWatcher requires macOS $MIN_MACOS or later."
    [[ -w "$(dirname "$APP")" ]] || fail "Use an administrator account to install into $(dirname "$APP")."
    [[ "$(readlink "$BOX" || true)" == "$BIN" || ! -e "$BOX" ]] ||
        fail "Another command already exists at $BOX"
}

# Everything is checked here, before the installed app is touched.
download() {
    echo "Downloading TextWatcher..."
    curl -fL --progress-bar --proto '=https,file' --proto-redir '=https' "$URL" -o "$TMP_DIR/app.zip" ||
        fail "Download failed. Nothing was changed."
    ditto -x -k "$TMP_DIR/app.zip" "$TMP_DIR" || fail "The download is damaged. Nothing was changed."
    codesign --verify --strict --deep "$TMP_DIR/TextWatcher.app" &&
        [[ "$(app_id "$TMP_DIR/TextWatcher.app")" == "$LABEL" ]] ||
        fail "The download is not a valid TextWatcher.app. Nothing was changed."
}

stop() {
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    pkill -f "^$BIN" || true  # Started by clicking the app
}

install_app() {
    echo "Installing..."
    mkdir -p "$BIN_DIR"

    # Copy next to the old app, then swap, so the installed app is never half-written.
    rm -rf "$APP.new"
    cp -R "$TMP_DIR/TextWatcher.app" "$APP.new"

    stop
    rm -rf "$APP"
    mv "$APP.new" "$APP"
    ln -sf "$BIN" "$BOX"
    rm -f "$OLD_PLIST"

    "$BIN" --register  # Starts it now and at each login
    sleep 2
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep "state = running" >/dev/null ||
        fail "TextWatcher is installed, but macOS could not start it."
}

has_path_line() {
    grep -qxF "$PATH_LINE" "$ZSHRC" 2>/dev/null
}

add_to_path() {
    [[ ":$PATH:" != *":$BIN_DIR:"* ]] || return 0

    if [[ "${SHELL##*/}" == zsh ]] && ! has_path_line; then
        # Start on a new line if the file does not end with one.
        { [[ -z "$(tail -c 1 "$ZSHRC" 2>/dev/null)" ]] || echo; echo "$PATH_LINE"; } 2>/dev/null >> "$ZSHRC" || true
    fi

    echo
    if has_path_line; then
        echo "The tw command was added to $ZSHRC."
        echo "Open a new Terminal window to use it."
    else
        echo "To use the tw command, add $BIN_DIR to your PATH."
    fi
}

remove_from_path() {
    has_path_line || return 0
    local OTHERS
    OTHERS="$(mktemp)"
    grep -vxF "$PATH_LINE" "$ZSHRC" > "$OTHERS" || [[ $? -eq 1 ]]  # 1: no other lines
    cat "$OTHERS" > "$ZSHRC"  # Keeps the file's permissions, or its link
    rm -f "$OTHERS"
}

summary() {
    echo
    echo "TextWatcher is installed and starts at login."
    echo
    echo "First time only:"
    echo "  1. In the System Settings page that opens, switch on TextWatcher,"
    echo "     then switch to another app."
    echo "  2. Click TextWatcher in Applications and choose Open Terminal"
    echo "     to add your Gemini key."
    echo
    echo "Then type ., after your text in any app to correct it."
}

uninstall() {
    stop
    if [[ -x "$BIN" ]]; then "$BIN" --unregister || true; fi
    rm -f "$OLD_PLIST"
    rm -f "$LOG_DIR/error.log"
    rmdir "$LOG_DIR" 2>/dev/null || true
    if [[ "$(readlink "$BOX" || true)" == "$BIN" ]]; then rm -f "$BOX"; fi
    rm -rf "$APP"
    remove_from_path

    echo "TextWatcher is removed. Your Gemini key is still in the Keychain."
    echo "To remove the key too:"
    echo "  security delete-generic-password -s com.textwatcher"
}

main() {
    check_basics

    case "${1:-}" in
        --uninstall) uninstall; return ;;
        -*) fail "Unknown option: $1. Use --uninstall, or no option to install." ;;
    esac

    check_mac
    TMP_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DIR"' EXIT
    download
    install_app
    summary
    add_to_path
}

# On the last line, so a script that was only partly downloaded does nothing.
main "$@"
