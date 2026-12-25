#!/bin/bash
# Build TextWatcher as a single program file, install it on this Mac and manage it.
# build.sh makes TextWatcher.app instead. Only one of the two can be installed.
set -euo pipefail

LABEL="com.textwatcher.agent"  # The program's ID
AGENT="com.textwatcher.binary"  # Its login item. Not the same as in TextWatcher.app.
SUBSYSTEM="com.textwatcher"
MIN_MACOS=14  # Oldest macOS that can run the app

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$PROJECT_DIR/TextWatcher.swift"
BUILD_DIR="$PROJECT_DIR/build"  # Kept after installing

APP="/Applications/TextWatcher.app"  # From build.sh
BIN_DIR="$HOME/.local/bin"
BIN="$BIN_DIR/textwatcher"
BOX="$BIN_DIR/tw"

AGENT_DIR="$HOME/Library/LaunchAgents"
PLIST="$AGENT_DIR/$AGENT.plist"

LOG_DIR="$HOME/Library/Logs/TextWatcher"
DOMAIN="gui/$(id -u)"

usage() {
    cat <<'EOF_USAGE'
Usage: ./build-binary.sh [action]

  (no action)   Build, then install
  --build       Compile, sign and test into build/, without installing
  --install     Install what is in build/ and start it
  --restart     Restart the app, or start it if it is stopped
  --stop        Stop the app until the next restart or login
  --status      Show whether the app is running
  --logs        Show live logs (Ctrl+C to leave)
  --uninstall   Remove the app. The Gemini key and error log stay.
  --help        Show this help
EOF_USAGE
}

is_loaded() {
    launchctl print "$DOMAIN/$AGENT" >/dev/null 2>&1
}

check_other() {
    [[ ! -e "$APP" ]] || {
        echo "TextWatcher.app is installed. Run ./build.sh --uninstall first." >&2
        exit 1
    }
}

build() {
    [[ -f "$SOURCE" ]] || {
        echo "Missing source: $SOURCE" >&2
        exit 1
    }

    command -v swiftc >/dev/null || {
        echo "Install Xcode Command Line Tools first: xcode-select --install" >&2
        exit 1
    }

    # SIGN_IDENTITY is the name of the signing certificate, or "-" for ad-hoc signing.
    # Other way: use the first development certificate found, without setting it yourself.
    # SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development: /{print $2; exit}')
    [[ -n "${SIGN_IDENTITY:-}" ]] || {
        echo "Set SIGN_IDENTITY to a certificate name, or to - for ad-hoc signing." >&2
        echo "List certificates: security find-identity -v -p codesigning" >&2
        exit 1
    }

    [[ "$SIGN_IDENTITY" == "-" ]] ||
        security find-identity -v -p codesigning | grep -F "\"$SIGN_IDENTITY\"" >/dev/null || {
        echo "SIGN_IDENTITY not found in the Keychain: $SIGN_IDENTITY" >&2
        exit 1
    }

    mkdir -p "$BUILD_DIR"

    # Built under another name until it passes, so --install never finds a failed build.
    local NEW="$BUILD_DIR/textwatcher.new"
    rm -f "$BUILD_DIR/textwatcher"

    echo "Compiling TextWatcher..."

    # Debug build for development
    # swiftc -O -D DEBUG "$SOURCE" -o "$NEW"

    # Release build for production
    # One file for Apple silicon and Intel Macs. macOS runs the matching part.
    for ARCH in arm64 x86_64; do
        swiftc -O -target "$ARCH-apple-macos$MIN_MACOS" "$SOURCE" -o "$BUILD_DIR/$ARCH"
    done
    lipo -create "$BUILD_DIR/arm64" "$BUILD_DIR/x86_64" -output "$NEW"

    # Sign with a stable identity so macOS keeps the Accessibility and Keychain
    # approvals across rebuilds. Ad-hoc signing ("-") needs them again after each install.

    echo "Signing with: $SIGN_IDENTITY"
    codesign --force --sign "$SIGN_IDENTITY" --identifier "$LABEL" "$NEW"

    echo "Running offline checks..."
    "$NEW" --self-test || {
        echo "Self-test failed. Existing installation is unchanged." >&2
        exit 1
    }

    mv -f "$NEW" "$BUILD_DIR/textwatcher"
    echo "Build complete: $BUILD_DIR/textwatcher"
}

xml_escape() {
    printf '%s' "$1" | sed 's/\&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'
}

write_plist() {
    cat > "$BUILD_DIR/agent.plist" <<EOF_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$AGENT</string>

    <key>ProgramArguments</key>
    <array>
        <string>$(xml_escape "$BIN")</string>
        <string>--agent</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>ThrottleInterval</key>
    <integer>10</integer>

    <key>StandardErrorPath</key>
    <string>$(xml_escape "$LOG_DIR/error.log")</string>
</dict>
</plist>
EOF_PLIST

    plutil -lint "$BUILD_DIR/agent.plist"
}

install_app() {
    check_other

    [[ -f "$BUILD_DIR/textwatcher" ]] || {
        echo "Nothing to install. Run ./build-binary.sh --build first." >&2
        exit 1
    }

    [[ ! "$SOURCE" -nt "$BUILD_DIR/textwatcher" ]] || {
        echo "TextWatcher.swift changed after the last build. Run ./build-binary.sh --build first." >&2
        exit 1
    }

    [[ "$(readlink "$BOX" || true)" == textwatcher || ! -e "$BOX" ]] || {
        echo "Another command already exists at $BOX" >&2
        exit 1
    }

    mkdir -p "$BIN_DIR" "$AGENT_DIR" "$LOG_DIR"

    echo "Creating LaunchAgent..."
    write_plist

    if is_loaded; then stop; fi

    # Copy next to the old file, then swap, so the installed app is never half-written.
    cp "$BUILD_DIR/textwatcher" "$BIN.new"
    mv -f "$BIN.new" "$BIN"
    ln -sf textwatcher "$BOX"  # The text box: tw
    cp "$BUILD_DIR/agent.plist" "$PLIST"

    chmod 644 "$PLIST"

    start

    echo
    echo "Installation complete."
    echo "Automatic startup at login enabled."
    echo "Executable: $BIN"
    echo "Text box: tw, or git commit -m \"\$(tw)\""
    echo "Runtime errors: $LOG_DIR/error.log"
    echo "Other actions: ./build-binary.sh --help"
}

start() {
    echo "Starting background service..."

    ERRORS_BEFORE=$(wc -l 2>/dev/null < "$LOG_DIR/error.log" || echo 0)

    launchctl enable "$DOMAIN/$AGENT"
    launchctl bootstrap "$DOMAIN" "$PLIST"
    launchctl print "$DOMAIN/$AGENT" >/dev/null

    # The agent opens the permission page itself when access is missing.
    sleep 2
    if tail -n +"$((ERRORS_BEFORE + 1))" "$LOG_DIR/error.log" 2>/dev/null | grep -q "Waiting for Accessibility permission"; then
        echo
        echo "Permission needed: in the System Settings page that opened, add or switch on"
        echo "$BIN, then switch to another app."
    fi
}

stop() {
    if is_loaded; then
        echo "Stopping TextWatcher..."
        launchctl bootout "$DOMAIN/$AGENT"
    else
        echo "TextWatcher is not running."
    fi
}

restart() {
    [[ -f "$PLIST" ]] || {
        echo "TextWatcher is not installed." >&2
        exit 1
    }

    if is_loaded; then
        launchctl kickstart -k "$DOMAIN/$AGENT"
        echo "TextWatcher restarted."
    else
        start
    fi
}

status() {
    if is_loaded; then
        launchctl print "$DOMAIN/$AGENT" | grep -E '^[[:space:]](state|pid) = '
    else
        echo "TextWatcher is not running."
    fi
}

uninstall() {
    check_other
    if is_loaded; then stop; fi
    rm -f "$PLIST" "$BIN"
    if [[ "$(readlink "$BOX" || true)" == textwatcher ]]; then rm -f "$BOX"; fi
    echo "TextWatcher removed. The Gemini key and error log were kept."
}

[[ "$(uname -s)" == Darwin ]] || {
    echo "This script requires macOS." >&2
    exit 1
}

[[ $# -le 1 ]] || {
    echo "Use one action at a time." >&2
    usage >&2
    exit 1
}

case "${1:-}" in
    "")          build; install_app ;;
    --build)     build ;;
    --install)   install_app ;;
    --restart)   restart ;;
    --stop)      stop ;;
    --status)    status ;;
    --logs)      log stream --predicate "subsystem == \"$SUBSYSTEM\"" --level debug --style compact ;;
    --uninstall) uninstall ;;
    --help)      usage ;;
    *)
        echo "Unknown action: $1" >&2
        usage >&2
        exit 1
        ;;
esac

# View historical logs
# log show --predicate 'subsystem == "com.textwatcher"' --last 1h --info --debug

# View runtime errors
# tail -F ~/Library/Logs/TextWatcher/error.log
