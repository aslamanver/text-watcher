#!/bin/bash
# Build TextWatcher.app, install it on this Mac and manage it.
# build-binary.sh makes a single program file instead. Only one of the two can be installed.
set -euo pipefail

LABEL="com.textwatcher.agent"  # The app's ID and its login item
SUBSYSTEM="com.textwatcher"
VERSION="1.1"  # Raise this before each release
REPO="aslamanver/textwatcher"  # GitHub owner/name
MIN_MACOS=14  # Oldest macOS that can run the app

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$PROJECT_DIR/TextWatcher.swift"
ICON="$PROJECT_DIR/icon/AppIcon.icns"
BUILD_DIR="$PROJECT_DIR/build"  # Kept after installing
ZIP="$BUILD_DIR/TextWatcher.zip"  # For sharing
TAP_DIR="$PROJECT_DIR/../homebrew-tap"  # The Homebrew repository, next to this one

APP="/Applications/TextWatcher.app"
BIN="$APP/Contents/MacOS/textwatcher"

BIN_DIR="$HOME/.local/bin"
OLD_BIN="$BIN_DIR/textwatcher"  # From build-binary.sh
BOX="$BIN_DIR/tw"

OLD_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"  # From older versions

LOG_DIR="$HOME/Library/Logs/TextWatcher"
DOMAIN="gui/$(id -u)"

usage() {
    cat <<'EOF_USAGE'
Usage: ./build.sh [action]

  (no action)   Build, then install
  --build       Compile, sign and test into build/, without installing
  --install     Install what is in build/ and start it
  --package     Make build/TextWatcher.zip from the built app, for sharing
  --release     Build, package and publish this version on GitHub
  --homebrew    Update Homebrew to this version, after --release
  --restart     Restart the app, or start it if it is stopped
  --stop        Stop the app until the next restart or login
  --status      Show whether the app is running
  --logs        Show live logs (Ctrl+C to leave)
  --uninstall   Remove the app. The Gemini key and error log stay.
  --help        Show this help
EOF_USAGE
}

is_loaded() {
    launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1
}

check_other() {
    [[ ! -e "$OLD_BIN" ]] || {
        echo "The single program file is installed. Run ./build-binary.sh --uninstall first." >&2
        exit 1
    }
}

build() {
    [[ -f "$SOURCE" ]] || {
        echo "Missing source: $SOURCE" >&2
        exit 1
    }

    [[ -f "$ICON" ]] || {
        echo "Missing icon: $ICON" >&2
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

    # Built in another folder until it passes, so --install never finds a failed build.
    local NEW="$BUILD_DIR/unfinished/TextWatcher.app"
    local NEW_BIN="$NEW/Contents/MacOS/textwatcher"
    rm -rf "$BUILD_DIR/TextWatcher.app" "$BUILD_DIR/unfinished" "$ZIP"
    mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"

    echo "Compiling TextWatcher..."

    # Debug build for development
    # swiftc -O -D DEBUG "$SOURCE" -o "$NEW_BIN"

    # Release build for production
    # One file for Apple silicon and Intel Macs. macOS runs the matching part.
    for ARCH in arm64 x86_64; do
        swiftc -O -target "$ARCH-apple-macos$MIN_MACOS" "$SOURCE" -o "$BUILD_DIR/$ARCH"
    done
    lipo -create "$BUILD_DIR/arm64" "$BUILD_DIR/x86_64" -output "$NEW_BIN"

    cp "$ICON" "$NEW/Contents/Resources/AppIcon.icns"
    write_info "$NEW/Contents/Info.plist"
    write_agent "$NEW/Contents/Library/LaunchAgents/$LABEL.plist"

    # Opened by clicking the dialog about a missing or wrong key.
    cat > "$NEW/Contents/Resources/set-key.command" <<'EOF_KEY'
#!/bin/bash
clear  # Hide the long path that Terminal shows
echo "tw --set-key"
# Terminal may close the window when this ends, so wait for Return first.
until (exec -a tw "$(dirname "$0")/../MacOS/textwatcher" --set-key); do
    read -r -p "Press Return to try again, or close this window. " || exit 1
    echo
done
read -r -p "Done. Press Return to close. "
EOF_KEY
    chmod +x "$NEW/Contents/Resources/set-key.command"

    # Sign with a stable identity so macOS keeps the Accessibility and Keychain
    # approvals across rebuilds. Ad-hoc signing ("-") needs them again after each install.

    echo "Signing with: $SIGN_IDENTITY"
    codesign --force --sign "$SIGN_IDENTITY" "$NEW"

    echo "Running offline checks..."
    "$NEW_BIN" --self-test || {
        echo "Self-test failed. Existing installation is unchanged." >&2
        exit 1
    }

    mv "$NEW" "$BUILD_DIR/TextWatcher.app"
    rmdir "$BUILD_DIR/unfinished"
    echo "Build complete: $BUILD_DIR/TextWatcher.app"
}

# LSUIElement: runs in the background, without a Dock icon.
write_info() {
    cat > "$1" <<EOF_INFO
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>$LABEL</string>
    <key>CFBundleName</key>
    <string>TextWatcher</string>
    <key>CFBundleExecutable</key>
    <string>textwatcher</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MIN_MACOS.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF_INFO

    plutil -lint "$1"
}

# Starts the app at login. macOS reads it from inside the app after --register.
write_agent() {
    mkdir -p "$(dirname "$1")"
    cat > "$1" <<EOF_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>

    <key>BundleProgram</key>
    <string>Contents/MacOS/textwatcher</string>

    <key>ProgramArguments</key>
    <array>
        <string>textwatcher</string>
        <string>--agent</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>ThrottleInterval</key>
    <integer>10</integer>
</dict>
</plist>
EOF_PLIST

    plutil -lint "$1"
}

check_build() {
    [[ -d "$BUILD_DIR/TextWatcher.app" ]] || {
        echo "Nothing is built yet. Run ./build.sh --build first." >&2
        exit 1
    }

    [[ ! "$SOURCE" -nt "$BUILD_DIR/TextWatcher.app/Contents/MacOS/textwatcher" ]] || {
        echo "TextWatcher.swift changed after the last build. Run ./build.sh --build first." >&2
        exit 1
    }
}

package() {
    check_build
    codesign --verify --strict --deep "$BUILD_DIR/TextWatcher.app"

    rm -f "$ZIP"
    ditto -c -k --keepParent --norsrc --noextattr "$BUILD_DIR/TextWatcher.app" "$ZIP"

    echo "Package complete: $ZIP"
    echo "SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
}

# Also run by .github/workflows/release.yml. Everything is checked before building.
release() {
    local TAG="v$VERSION" HEAD MAIN

    command -v gh >/dev/null || {
        echo "Install the GitHub command first: brew install gh" >&2
        exit 1
    }

    gh auth status >/dev/null 2>&1 || {
        echo "Sign in to GitHub first: gh auth login" >&2
        exit 1
    }

    [[ "${SIGN_IDENTITY:-}" != "-" ]] || {
        echo "A release needs a certificate. Without one, macOS asks for permission after each update." >&2
        exit 1
    }

    # The release must match the code that people see on GitHub.
    HEAD="$(git -C "$PROJECT_DIR" rev-parse --verify -q HEAD || true)"
    MAIN="$(git -C "$PROJECT_DIR" ls-remote origin refs/heads/main | cut -f1)"
    [[ -n "$HEAD" && "$HEAD" == "$MAIN" && -z "$(git -C "$PROJECT_DIR" status --porcelain)" ]] || {
        echo "Commit your changes and push them to main first." >&2
        exit 1
    }

    if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
        echo "$TAG is already released. Raise VERSION in build.sh, then commit and push." >&2
        exit 1
    fi

    build
    package
    gh release create "$TAG" "$ZIP" --repo "$REPO" --target "$HEAD" \
        --title "TextWatcher $VERSION" --generate-notes
}

# The release workflow does the same on GitHub when it has the TAP_KEY secret.
homebrew() {
    local CASK="Casks/textwatcher.rb" SHA

    [[ -f "$TAP_DIR/$CASK" ]] || {
        echo "Missing $CASK in $TAP_DIR" >&2
        exit 1
    }
    cd "$TAP_DIR"

    [[ -z "$(git status --porcelain)" ]] || {
        echo "Commit or undo your own changes in homebrew-tap first." >&2
        exit 1
    }
    git pull --quiet --ff-only

    # From the release, not from build/: people download that one.
    SHA="$(curl -fsSL "https://github.com/$REPO/releases/download/v$VERSION/TextWatcher.zip" | shasum -a 256 | cut -d' ' -f1)" || {
        echo "v$VERSION is not released yet. Run ./build.sh --release first." >&2
        exit 1
    }

    sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
    if git diff --quiet; then
        echo "Homebrew already has $VERSION."
        return
    fi
    git --no-pager diff --unified=0 "$CASK"
    git commit --quiet -m "TextWatcher $VERSION" "$CASK"
    git push --quiet
    echo "Homebrew now has $VERSION."
}

install_app() {
    check_other

    check_build

    [[ "$(readlink "$BOX" || true)" == "$BIN" || ! -e "$BOX" ]] || {
        echo "Another command already exists at $BOX" >&2
        exit 1
    }

    mkdir -p "$BIN_DIR"

    stop

    # Copy next to the old app, then swap, so the installed app is never half-written.
    rm -rf "$APP.new"
    cp -R "$BUILD_DIR/TextWatcher.app" "$APP.new"
    rm -rf "$APP"
    mv "$APP.new" "$APP"
    ln -sf "$BIN" "$BOX"  # The text box: tw
    rm -f "$OLD_PLIST"

    start

    echo
    echo "Installation complete."
    echo "Automatic startup at login enabled."
    echo "App: $APP"
    echo "Text box: tw, or git commit -m \"\$(tw)\""
    echo "Runtime errors: $LOG_DIR/error.log"
    echo "Other actions: ./build.sh --help"
}

start() {
    echo "Starting background service..."

    ERRORS_BEFORE=$(wc -l 2>/dev/null < "$LOG_DIR/error.log" || echo 0)

    "$BIN" --register
    sleep 2
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep "state = running" >/dev/null || {
        echo "TextWatcher is installed, but macOS could not start it." >&2
        exit 1
    }

    # The agent opens the permission page itself when access is missing.
    if tail -n +"$((ERRORS_BEFORE + 1))" "$LOG_DIR/error.log" 2>/dev/null | grep -q "Waiting for Accessibility permission"; then
        echo
        echo "Permission needed: in the System Settings page that opened, add or switch on"
        echo "TextWatcher, then switch to another app."
    fi
}

stop() {
    if is_loaded; then
        echo "Stopping TextWatcher..."
        launchctl bootout "$DOMAIN/$LABEL"
    elif pkill -f "^$BIN"; then  # Started by clicking the app
        echo "Stopping TextWatcher..."
    else
        echo "TextWatcher is not running."
    fi
}

restart() {
    [[ -x "$BIN" ]] || {
        echo "TextWatcher is not installed." >&2
        exit 1
    }

    if is_loaded; then
        launchctl kickstart -k "$DOMAIN/$LABEL"
        echo "TextWatcher restarted."
    else
        start
    fi
}

status() {
    if is_loaded; then
        launchctl print "$DOMAIN/$LABEL" | grep -E '^[[:space:]](state|pid) = '
    elif pgrep -f "^$BIN" >/dev/null; then
        echo "TextWatcher is running. It was started by clicking the app."
    else
        echo "TextWatcher is not running."
    fi
}

uninstall() {
    check_other
    stop
    if [[ -x "$BIN" ]]; then "$BIN" --unregister; fi
    rm -f "$OLD_PLIST"
    rm -rf "$APP"
    if [[ "$(readlink "$BOX" || true)" == "$BIN" ]]; then rm -f "$BOX"; fi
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
    --package)   package ;;
    --release)   release ;;
    --homebrew)  homebrew ;;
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
