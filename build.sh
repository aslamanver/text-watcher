#!/bin/bash
# Build TextWatcher.app, install it on this Mac and manage it.
# build-binary.sh makes a single program file instead. Only one of the two can be installed.
set -euo pipefail

LABEL="com.textwatcher.agent"  # The app's ID and its login item
SUBSYSTEM="com.textwatcher"
VERSION="1.3"  # Raise this before each release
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
  --tag         Tag this version and push the tag. GitHub then releases it.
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

# SIGN_IDENTITY is the certificate that signs the app:
#   already set   used as it is ("-" means without a certificate)
#   not set       the only development certificate, or the one you choose
# The same functions are in build-binary.sh.
certificate_guide() {
    cat <<'EOF'

Create a free certificate. You need Xcode and an Apple Account:

  1. Open Xcode > Settings > Apple Accounts and sign in.
  2. Select your account, then your Personal Team.
  3. Click Manage Certificates, then + > Apple Development.
  4. Run this script again. It finds the certificate by itself.

The certificate contains the email address of your Apple Account.
People you share the app with can see it.
EOF
}

no_certificate() {
    local ANSWER=""

    cat >&2 <<'EOF'
No development certificate found.

  1. Continue without one (ad-hoc). TextWatcher works on this Mac, but
     macOS asks for permission again after each build.
  2. Show me how to create a free one.

EOF
    [[ -t 0 ]] || {
        echo "To continue without one: export SIGN_IDENTITY=\"-\"" >&2
        exit 1
    }

    read -r -p "Choose 1 or 2 (Return to stop): " ANSWER || true
    case "$ANSWER" in
        1) SIGN_IDENTITY="-" ;;
        2) certificate_guide; exit 1 ;;
        *) echo "Stopped. Nothing was built." >&2; exit 1 ;;
    esac
}

choose_certificate() {
    local NAME ANSWER="" I
    local NAMES=()

    if [[ -n "${SIGN_IDENTITY:-}" ]]; then
        [[ "$SIGN_IDENTITY" == "-" ]] ||
            security find-identity -v -p codesigning | grep -F "\"$SIGN_IDENTITY\"" >/dev/null || {
            echo "SIGN_IDENTITY not found in the Keychain: $SIGN_IDENTITY" >&2
            echo "To see your certificate names: security find-identity -v -p codesigning" >&2
            exit 1
        }
        return 0
    fi

    while IFS= read -r NAME; do
        NAMES+=("$NAME")
    done < <(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development: / && !seen[$2]++ {print $2}')

    case ${#NAMES[@]} in
        0) no_certificate; return 0 ;;
        1) SIGN_IDENTITY="${NAMES[0]}"; return 0 ;;
    esac

    echo "You have more than one development certificate:" >&2
    for I in "${!NAMES[@]}"; do echo "  $((I + 1)). ${NAMES[I]}" >&2; done
    echo >&2
    [[ -t 0 ]] || {
        echo "Choose one: export SIGN_IDENTITY=\"Apple Development: ...\"" >&2
        exit 1
    }

    read -r -p "Choose 1-${#NAMES[@]} (Return to stop): " ANSWER || true
    [[ "$ANSWER" =~ ^[1-9][0-9]?$ && "$ANSWER" -le ${#NAMES[@]} ]] || {
        echo "Stopped. Nothing was built." >&2
        exit 1
    }
    SIGN_IDENTITY="${NAMES[ANSWER - 1]}"

    echo
    echo "To skip this question next time, add this line to ~/.zshrc:"
    echo "  export SIGN_IDENTITY=\"$SIGN_IDENTITY\""
    echo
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

    choose_certificate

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

# A release must match the code that people see on GitHub.
check_pushed() {
    local HEAD MAIN
    HEAD="$(git -C "$PROJECT_DIR" rev-parse --verify -q HEAD || true)"
    MAIN="$(git -C "$PROJECT_DIR" ls-remote origin refs/heads/main | cut -f1)"
    [[ -n "$HEAD" && "$HEAD" == "$MAIN" && -z "$(git -C "$PROJECT_DIR" status --porcelain)" ]] || {
        echo "Commit your changes and push them to main first." >&2
        exit 1
    }
}

# Starts .github/workflows/release.yml, which builds and publishes the release.
tag() {
    local TAG="v$VERSION" FOUND

    FOUND="$(git -C "$PROJECT_DIR" ls-remote origin "refs/tags/$TAG")"
    [[ -z "$FOUND" ]] || {
        echo "$TAG is already on GitHub. Raise VERSION in build.sh, then commit and push." >&2
        exit 1
    }
    check_pushed

    # A tag that is only on this Mac is left from a push that failed.
    if git -C "$PROJECT_DIR" rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
        [[ "$(git -C "$PROJECT_DIR" rev-parse "$TAG^{commit}")" == "$(git -C "$PROJECT_DIR" rev-parse HEAD)" ]] || {
            echo "$TAG exists on this Mac for an older commit. Remove it first: git tag -d $TAG" >&2
            exit 1
        }
    else
        git -C "$PROJECT_DIR" tag -m "$TAG" "$TAG"
    fi

    git -C "$PROJECT_DIR" push --quiet origin "refs/tags/$TAG"
    echo "$TAG is on GitHub. The release is ready in a few minutes:"
    echo "https://github.com/$REPO/actions"
}

# Also run by .github/workflows/release.yml. Everything is checked before building.
release() {
    local TAG="v$VERSION" HEAD

    command -v gh >/dev/null || {
        echo "Install the GitHub command first: brew install gh" >&2
        exit 1
    }

    gh auth status >/dev/null 2>&1 || {
        echo "Sign in to GitHub first: gh auth login" >&2
        exit 1
    }

    choose_certificate
    [[ "$SIGN_IDENTITY" != "-" ]] || {
        echo "A release needs a certificate. Without one, macOS asks for permission after each update." >&2
        exit 1
    }

    check_pushed
    HEAD="$(git -C "$PROJECT_DIR" rev-parse HEAD)"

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
    --tag)       tag ;;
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
