#!/bin/bash
#
# Assembles uDeck.app from a release build.
#
# SwiftPM does not produce application bundles, so this does it by hand — which
# is a handful of directories and a plist, and needs no Xcode project. The
# binary already carries the Info.plist in its __TEXT section, so a development
# build runs perfectly well without any of this; the bundle exists for handing a
# copy to somebody else.
#
# Usage:  Scripts/make-app.sh [--debug] [--install] [--sign IDENTITY] [--dmg]
#                             [--test-feed URL --test-key PUBLIC_KEY]
#                             [--test-plugins BASE_URL]
#                             [--out DIR] [--version X.Y.Z] [--build N] [--zip]
#                             [--prebuilt DIR]
#
# --debug bundles the debug build instead of the release one, into
# dist/uDeck-debug.app. It exists because a bare `.build/debug/uDeck` is not an
# application as far as macOS is concerned: it has no Resources, so it shows the
# system's generic executable tile wherever an icon is asked for, and the
# embedded Info.plist is all it has to go on. Working against a real bundle
# means the copy being developed behaves like the copy being shipped — same
# icon, same layout, same Sparkle framework beside it — while the released
# application stays installed and untouched. It is also its own application:
# `place.unicorns.udeck.debug`, with no update feed, so it can sit beside the
# release without taking its login item or updating itself into a second copy of
# it.
#
# --test-feed and --test-key build the release configuration against a throwaway
# appcast and public key, which is how the end-to-end lab in `e2e/` tests an
# update without going near the real feed.
#
# --test-plugins points the official plugin catalogue at a fake GitHub: its API
# at BASE_URL/api and its raw file host at BASE_URL/raw, which is how the lab
# tests installing plugins without going near github.com. The repository's name
# stays the shipped one; its number (UDeckPluginsRepositoryID), which the
# catalogue's daily describe is held to, becomes the fake's own,
# TEST_PLUGINS_REPOSITORY_ID below. The same fake answers as two GitLabs, each on
# a port of its own on BASE_URL's host (TEST_GITLAB_PORTS below), and the build
# carries where: UDeckPluginsHostMap, {host: base URL}, which a build as shipped
# never has.
#
# The lab also needs three things an ordinary build does not. --out puts the
# bundle somewhere other than dist/, so a test build never lands where the
# copies a person uses are kept. --version and --build set the two version keys
# — the one people read and CFBundleVersion, which is the one Sparkle compares —
# so that two builds of one commit can stand as an update pair. --zip leaves the
# bundle only as a zip: a lab build carries the *release's* bundle identifier,
# so an unpacked copy on this Mac could take the release's login item merely by
# being launched. It is unpacked inside the test machine and nowhere else.
#
# --prebuilt DIR assembles the bundle from binaries already compiled into DIR —
# uDeck, udeck-plugin, Sparkle.framework and any resource bundles, as
# `swift build -c release` leaves them — instead of compiling. The lab's GitHub
# workflow compiles once and hands the same binaries to every job that runs
# checks; the lab itself refuses a DIR compiled from another commit.
#
# The bundle carries the udeck-plugin command too, at Contents/Helpers/udeck-plugin,
# built from the same checkout and signed with the bundle: Settings → Plugins →
# "Install command" links it into ~/.local/bin, so the command a person types is
# whichever uDeck they have, and updates with it. Contents/Helpers rather than
# Contents/MacOS: a tool in MacOS is taken for the application itself — by
# Bundle.main, which would hand it uDeck's Info.plist, and by macOS.
#
# Beside it, Contents/Helpers/udeck-agentd: the helper that owns the chat's
# agents, so that they keep working while uDeck quits, crashes or updates.
# uDeck registers it with SMAppService from the launch agent written below,
# Contents/Library/LaunchAgents/<bundle id>.agentd.plist.
#
# Without --sign the bundle is ad-hoc signed. That is enough for the machine it
# was built on and not enough for anyone else: macOS will refuse a downloaded
# ad-hoc copy on first launch, and the person opening it has to right-click and
# choose Open. Notarisation needs a paid Developer ID, and when there is one,
# `--sign "Developer ID Application: …"` plus `xcrun notarytool` is the whole
# difference — nothing about the build changes.

set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="-"
MAKE_DMG=0
INSTALL=0
CONFIG="release"
TEST_FEED=""
TEST_KEY=""
TEST_PLUGINS=""
OUT="dist"
SET_VERSION=""
SET_BUILD=""
MAKE_ZIP=0
PREBUILT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --sign) IDENTITY="$2"; shift 2 ;;
        --dmg) MAKE_DMG=1; shift ;;
        --debug) CONFIG="debug"; shift ;;
        --install) INSTALL=1; shift ;;
        --test-feed) TEST_FEED="$2"; shift 2 ;;
        --test-key) TEST_KEY="$2"; shift 2 ;;
        --test-plugins) TEST_PLUGINS="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --version) SET_VERSION="$2"; shift 2 ;;
        --build) SET_BUILD="$2"; shift 2 ;;
        --zip) MAKE_ZIP=1; shift ;;
        --prebuilt) PREBUILT="$2"; shift 2 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

if [ -z "$OUT" ]; then
    echo "--out needs a directory" >&2
    exit 2
fi
if [ "$MAKE_ZIP" = "1" ] && { [ "$INSTALL" = "1" ] || [ "$MAKE_DMG" = "1" ]; }; then
    # --zip removes the bundle it made; the other two need it.
    echo "--zip cannot be combined with --install or --dmg" >&2
    exit 2
fi
if [ "$MAKE_ZIP" = "1" ] && [ "$OUT" = "dist" ]; then
    # --zip removes the bundle it packed, and dist/ is where the copies a person
    # builds and uses live. A zipped build says where it goes.
    echo "--zip needs --out: it removes the bundle it packed, and that must not be dist/" >&2
    exit 2
fi

if [ -n "$TEST_FEED$TEST_KEY" ]; then
    if [ -z "$TEST_FEED" ] || [ -z "$TEST_KEY" ]; then
        echo "--test-feed and --test-key are only useful together" >&2
        exit 2
    fi
    if [ "$CONFIG" = "debug" ]; then
        # A debug build carries no feed at all (see below), so pointing one at a
        # test feed would silently do nothing.
        echo "--test-feed builds the release configuration; drop --debug" >&2
        exit 2
    fi
fi

if [ -n "$TEST_PLUGINS" ]; then
    case "$TEST_PLUGINS" in
        http://*|https://*) ;;
        *) echo "--test-plugins needs a base URL, http:// or https://" >&2; exit 2 ;;
    esac
    if [ "$CONFIG" = "debug" ]; then
        echo "--test-plugins builds the release configuration; drop --debug" >&2
        exit 2
    fi
fi

if [ -n "$PREBUILT" ] && [ "$CONFIG" = "debug" ]; then
    echo "--prebuilt takes release binaries; drop --debug" >&2
    exit 2
fi
if [ -n "$PREBUILT" ] && [ ! -f "$PREBUILT/uDeck" ]; then
    echo "--prebuilt $PREBUILT has no uDeck in it" >&2
    exit 2
fi
if [ -n "$PREBUILT" ] && [ ! -f "$PREBUILT/udeck-agentd" ]; then
    echo "--prebuilt $PREBUILT has no udeck-agentd in it" >&2
    exit 2
fi

if [ "$CONFIG" = "debug" ]; then
    APP="$OUT/uDeck-debug.app"
    BUILT="./.build/debug/uDeck"
elif [ -n "$PREBUILT" ]; then
    APP="$OUT/uDeck.app"
    BUILT="$PREBUILT/uDeck"
else
    APP="$OUT/uDeck.app"
    BUILT="./.build/release/uDeck"
fi
# The command, built beside the application from the plugin format's package,
# which the application's own package links by path.
COMMAND="$(dirname "$BUILT")/udeck-plugin"
# The helper that owns the chat's agents, a product of this package.
AGENTD="$(dirname "$BUILT")/udeck-agentd"
PLIST="Sources/uDeck/Support/Info.plist"
VERSION="${SET_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")}"

echo "==> Building uDeck $VERSION for $CONFIG"
if [ -n "$PREBUILT" ]; then
    echo "==> Taking the binaries compiled in $PREBUILT"
elif [ "$CONFIG" = "debug" ]; then
    swift build
    swift build --product udeck-plugin
    swift build --product udeck-agentd
else
    swift build -c release
    swift build -c release --product udeck-plugin
    swift build -c release --product udeck-agentd
fi

echo "==> Assembling $APP"
# A zipped build is a lab build: it carries the *release's* bundle identifier, so
# a copy left unpacked on this Mac could take the release's login item merely by
# being launched. The bundle is therefore removed however this script ends — a
# failed codesign, a full disk, a signal — and not only on the way out of a
# successful run.
#
# Three traps, each measured rather than assumed. EXIT covers an ordinary failure
# under `set -e`. It is not enough on its own: killed by SIGTERM while waiting for
# a child, bash sometimes dies without running it (twice in twenty tries), and the
# bundle stayed. The INT and TERM traps close that hole; the price is that bash
# acts on the signal only once the command it is running returns, which is
# immediate when — as the lab does — the whole process group is signalled.
if [ "$MAKE_ZIP" = "1" ]; then
    trap 'rm -rf "$APP"' EXIT
    trap 'rm -rf "$APP"; exit 130' INT
    trap 'rm -rf "$APP"; exit 143' TERM
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BUILT" "$APP/Contents/MacOS/uDeck"
cp "$COMMAND" "$APP/Contents/Helpers/udeck-plugin"
cp "$AGENTD" "$APP/Contents/Helpers/udeck-agentd"
cp "$PLIST" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The two version keys. CFBundleVersion is the one Sparkle compares when it
# decides whether an update is newer, so an update pair differs in both.
if [ -n "$SET_VERSION" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $SET_VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "$SET_BUILD" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $SET_BUILD" "$APP/Contents/Info.plist"
fi

# A debug build is a different application as far as macOS is concerned, and it
# does not update itself.
#
# Both halves were measured in a virtual machine rather than assumed. A second
# copy carrying the *release's* bundle identifier takes over the release's login
# item merely by being launched — one record exists per identifier, and the copy
# that ran last owns it — and switching "Open at Login" off in either copy
# switches it off for both. Sparkle then closes the loop: offered a release
# update, a debug build installs it over itself and becomes a second copy of the
# release identifier again. Hence no feed here.
if [ "$CONFIG" = "debug" ]; then
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${BUNDLE_ID}.debug" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
fi

# A lab build is the release pointed at a throwaway feed and signing key, so an
# end-to-end update test never involves the real ones. Both are baked into the
# bundle rather than passed at run time because Sparkle relaunches the
# application to install an update, and an environment override does not survive
# that relaunch. The feed is plain HTTP on the loopback address inside the test
# machine (see `NSAllowsLocalNetworking` below).
if [ -n "$TEST_FEED" ]; then
    /usr/libexec/PlistBuddy -c "Set :SUFeedURL $TEST_FEED" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $TEST_KEY" "$APP/Contents/Info.plist"
fi

# The same for the plugin catalogue: the address is baked in rather than passed
# at run time for the same reason, and because the lab tests the release build.
# With it, the number the fake answers the official repository's description
# with: the one e2e/fixtures/plugin-repository/id says, which the lab's tests
# hold this to — not GitHub's own, so that a lab build that kept the shipped
# number would stop its catalogue at its first describe.
TEST_PLUGINS_REPOSITORY_ID=900000001
# The GitLabs the fake answers as, and github.com's web where Sign in asks
# (stage 4, R6), each host on its own port of BASE_URL's host, as
# e2e/udeck_e2e/config.py's HOST_MAP_PORTS names them — which the lab's tests
# hold this to: "host=port", one a line.
#
# And the applications a lab build signs in as: made-up ids only the fake knows
# (config.py's LAB_SIGN_IN), over the shipped ones — a lab build never asks
# github.com or gitlab.com to sign anybody in.
TEST_SIGN_IN="UDeckGitHubAppClientID=Iv1.lab-udeck-github
UDeckGitHubAppSlug=udeck-lab
UDeckGitLabComClientID=lab-udeck-gitlab-com"
TEST_GITLAB_PORTS="gitlab.example.test=8768
gitlab.com=8769
github.com=8770"
BASE="${TEST_PLUGINS%/}"
if [ -n "$TEST_PLUGINS" ]; then
    /usr/libexec/PlistBuddy -c "Set :UDeckPluginsAPIBase $BASE/api" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :UDeckPluginsRawBase $BASE/raw" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :UDeckPluginsRepositoryID $TEST_PLUGINS_REPOSITORY_ID" "$APP/Contents/Info.plist"
    # http://127.0.0.1:8766 → http and 127.0.0.1: the fake's scheme and host, the GitLabs' ports.
    SCHEME="${BASE%%://*}"
    AUTHORITY="${BASE#*://}"
    AUTHORITY="${AUTHORITY%%/*}"
    HOSTNAME_ONLY="${AUTHORITY%:*}"
    /usr/libexec/PlistBuddy -c "Delete :UDeckPluginsHostMap" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Add :UDeckPluginsHostMap dict" "$APP/Contents/Info.plist"
    for entry in $TEST_GITLAB_PORTS; do
        /usr/libexec/PlistBuddy -c "Add :UDeckPluginsHostMap:${entry%%=*} string $SCHEME://$HOSTNAME_ONLY:${entry#*=}" \
            "$APP/Contents/Info.plist"
    done
    for entry in $TEST_SIGN_IN; do
        /usr/libexec/PlistBuddy -c "Delete :${entry%%=*}" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
        /usr/libexec/PlistBuddy -c "Add :${entry%%=*} string ${entry#*=}" "$APP/Contents/Info.plist"
    done
fi

# `NSAllowsLocalNetworking` is there so that either can be plain HTTP on the
# loopback address inside the test machine. Sparkle's own fetch was measured not
# to need it (a released 0.5.0, which lacks it, fetched a plain-HTTP feed on
# 127.0.0.1 in the e2e lab on 2026-10-09); uDeck's fetch of the catalogue without
# it has not been measured.
if [ -n "$TEST_FEED$TEST_PLUGINS" ]; then
    /usr/libexec/PlistBuddy -c "Delete :NSAppTransportSecurity" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$APP/Contents/Info.plist"
fi

# The icon, in both of the forms a bundle can carry it: Assets.car is what
# macOS 26 and later read, and where the glass is still a material the system
# draws rather than a picture of one; the .icns is the same icon flattened, for
# earlier systems. Both are committed, so an ordinary build needs neither Xcode
# nor a rendering step; `Scripts/make-icon.sh` rebuilds them from
# `Sources/uDeck/Support/uDeck.icon` when the icon itself changes.
for icon in Assets.car uDeck.icns; do
    [ -f "Sources/uDeck/Support/$icon" ] || continue
    cp "Sources/uDeck/Support/$icon" "$APP/Contents/Resources/$icon"
done

# Any SwiftPM resource bundles that exist alongside the binary belong inside.
for bundle in "$(dirname "$BUILT")"/*.bundle; do
    [ -e "$bundle" ] || continue
    cp -R "$bundle" "$APP/Contents/Resources/"
done

# Frameworks the binary links against have to travel with it. Sparkle carries
# its own helpers — Autoupdate and the XPC services that install an update while
# the application it is replacing is shutting down — so it is copied whole
# rather than reduced to a dylib.
if [ -d "$(dirname "$BUILT")/Sparkle.framework" ]; then
    echo "==> Embedding Sparkle.framework"
    mkdir -p "$APP/Contents/Frameworks"
    cp -R "$(dirname "$BUILT")/Sparkle.framework" "$APP/Contents/Frameworks/"
fi

# The helper's launch agent, for SMAppService.agent(plistName:). Written here,
# after the identifier is final, because a debug build's helper is a helper of
# its own: its label, and the socket it listens on, follow the bundle
# identifier (HostPaths), so the release's and a debug build's never meet.
#
# MachServices: uDeck reaches it through XPC, and launchd starts it on demand
# when uDeck connects — no process while nobody uses the chat; it leaves by
# itself when idle, and after uDeck asks it to quit so that an updated copy
# takes over. ExitTimeOut: at logout its agents get the time to end their turns
# cleanly (the helper allows itself 25 s of it). Interactive: the agents it
# starts build and test code for a person who is waiting, and a Background
# job's children would be throttled with it. Aqua: only in a login session with
# a screen, where uDeck itself runs.
FINAL_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
AGENT_LABEL="$FINAL_ID.agentd"
mkdir -p "$APP/Contents/Library/LaunchAgents"
AGENT_PLIST="$APP/Contents/Library/LaunchAgents/$AGENT_LABEL.plist"
/usr/libexec/PlistBuddy \
    -c "Add :Label string $AGENT_LABEL" \
    -c "Add :BundleProgram string Contents/Helpers/udeck-agentd" \
    -c "Add :AssociatedBundleIdentifiers array" \
    -c "Add :AssociatedBundleIdentifiers:0 string $FINAL_ID" \
    -c "Add :MachServices dict" \
    -c "Add :MachServices:$AGENT_LABEL bool true" \
    -c "Add :ExitTimeOut integer 30" \
    -c "Add :ProcessType string Interactive" \
    -c "Add :LimitLoadToSessionType string Aqua" \
    "$AGENT_PLIST" >/dev/null
plutil -lint "$AGENT_PLIST" >/dev/null

# No provisioning profile, ever. A profile is what ties a build to devices
# registered by UDID, and the Apple Developer account allows 100 devices per
# family a year for all its apps together — slots the operator keeps for his
# other apps. uDeck is distributed with Developer ID and notarisation, which
# need no profile and register no device; anything that would need one (a
# restricted entitlement, an embedded profile) is refused here rather than
# discovered in the account.
PROFILES="$(find "$APP" -name '*.provisionprofile' -print)"
if [ -n "$PROFILES" ]; then
    echo "The bundle carries a provisioning profile; uDeck must not use any device slot:" >&2
    echo "$PROFILES" >&2
    exit 1
fi

echo "==> Signing with identity: $IDENTITY"

# A Developer ID signs for distribution: a secure timestamp, and the full
# hardened runtime. Anything else — ad-hoc, or the lab's self-signed identity
# of its own run (`.github/workflows/lab.yml`: two builds signed alike, so that
# one's helper accepts the next, as with a Developer ID) — has no team, so it
# takes the ad-hoc build's entitlements and no timestamp.
case "$IDENTITY" in
    "Developer ID Application:"*) DISTRIBUTION=1 ;;
    *) DISTRIBUTION=0 ;;
esac

# See the comment in the file itself. Scoped to ad-hoc so that a Developer ID
# build keeps library validation, which is the point of the hardened runtime.
SIGN_FLAGS=(--force --options runtime --sign "$IDENTITY")
if [ "$DISTRIBUTION" = 0 ]; then
    SIGN_FLAGS+=(--entitlements Scripts/adhoc.entitlements)
else
    # Notarisation refuses a Developer ID signature without a secure timestamp
    # from Apple's server. An ad-hoc signature cannot carry one.
    SIGN_FLAGS+=(--timestamp)
fi
# The hardened runtime is enabled now rather than later: it is what
# notarisation will require, and finding out that something in the app is
# incompatible with it is much cheaper today than on the day of a release.
#
# Inside out: a nested framework has to be signed before the bundle that
# contains it, because signing the outer one seals a hash of the inner. `--deep`
# is documented as unsuitable for exactly this and is kept only for whatever it
# still reaches that is not named here.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE" ]; then
    # Sparkle arrives signed by whoever built it, and a nested signature from
    # another team is not usable inside an ad-hoc signed application: dyld
    # refuses the framework with "different Team IDs" and the app does not
    # launch at all. Everything is therefore re-signed with this build's
    # identity, innermost first — the XPC services and the updater helper, then
    # the version directory, then the framework — because signing a bundle
    # seals a hash of what is inside it, and anything signed afterwards
    # invalidates that seal.
    #
    # The order and the pieces are Sparkle's own, from its documentation on
    # re-signing it for distribution: the Installer and Downloader services,
    # Autoupdate, Updater.app, then the framework. Autoupdate is a tool of its
    # own inside the version directory, so signing the directory does not reach
    # it, and notarisation looks at every executable in the bundle. The
    # Downloader keeps the entitlements Sparkle gave it (Sparkle 2.6 and later
    # ship it with them); the ad-hoc entitlements are this application's, not
    # its, so they are not added there.
    for helper in "$SPARKLE/Versions/B/XPCServices/"*.xpc; do
        [ -e "$helper" ] || continue
        if [ "$(basename "$helper")" = "Downloader.xpc" ]; then
            codesign --force --options runtime --sign "$IDENTITY" --preserve-metadata=entitlements \
                $([ "$DISTRIBUTION" = 0 ] || echo --timestamp) "$helper"
        else
            codesign "${SIGN_FLAGS[@]}" "$helper"
        fi
    done
    for helper in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app"; do
        [ -e "$helper" ] || continue
        codesign "${SIGN_FLAGS[@]}" "$helper"
    done
    codesign "${SIGN_FLAGS[@]}" "$SPARKLE/Versions/B"
    codesign "${SIGN_FLAGS[@]}" "$SPARKLE"
fi
# The command, before the bundle that holds it, for the same reason: signing
# the bundle seals a hash of it. Signed alone it is its own code, with its own
# identifier, and runs through the link in ~/.local/bin as it does in place.
codesign "${SIGN_FLAGS[@]}" "$APP/Contents/Helpers/udeck-plugin"
# The helper too, under an identifier of its own: it is what Full Disk Access
# is granted to and what launchd runs, and with a Developer ID that grant
# outlives updates. It loads no one else's libraries, so it needs none of the
# ad-hoc build's entitlements.
AGENTD_FLAGS=(--force --options runtime --sign "$IDENTITY" --identifier "$AGENT_LABEL")
[ "$DISTRIBUTION" = 0 ] || AGENTD_FLAGS+=(--timestamp)
codesign "${AGENTD_FLAGS[@]}" "$APP/Contents/Helpers/udeck-agentd"
# Not `--deep`: it would re-sign the framework's contents in its own order and
# undo the inside-out pass above. Apple documents `--deep` as unsuitable for
# signing an application for distribution, and this is why.
codesign "${SIGN_FLAGS[@]}" "$APP"
# Verified deep and strict, though: every nested piece — the command, Sparkle
# and its helpers — has to hold its own seal, and the bundle's has to cover
# them as they are.
codesign --verify --deep --strict --verbose=2 "$APP"

if [ "$IDENTITY" = "-" ]; then
    # printf, not a here-document: bash 3.2 writes those to /var/tmp whatever
    # TMPDIR says, and the lab's tests run this script on the Mac they run on.
    printf '%s\n' '' \
        '    This build is ad-hoc signed. On any machine other than this one, macOS will' \
        '    refuse to open it on the first attempt; right-click the app and choose Open' \
        '    to get the dialog that lets you through. For a build you can hand out' \
        '    without that step, sign with a Developer ID and notarise it.' \
        ''
fi

# An application outside one of the Applications folders does not get its icon
# everywhere. Measured: the same ad-hoc signed bundle shows the system's
# placeholder tile in Stage Manager's strip when it is run from a build
# directory, and its own icon when it is run from ~/Applications or
# /Applications — bundle identifier and contents unchanged, only the path. So a
# copy that is going to be used rather than tested belongs in one of them.
if [ "$INSTALL" = "1" ]; then
    DEST="$HOME/Applications/$(basename "$APP")"
    echo "==> Installing to $DEST"
    rm -rf "$DEST"
    mkdir -p "$HOME/Applications"
    # ditto rather than cp -R: it keeps the symlinks and extended attributes a
    # signed bundle is made of, and a copy that loses them will not launch.
    ditto "$APP" "$DEST"
fi

if [ "$MAKE_DMG" = "1" ]; then
    echo "==> Making $OUT/uDeck-$VERSION.dmg"
    rm -f "$OUT/uDeck-$VERSION.dmg"
    hdiutil create -volname "uDeck $VERSION" -srcfolder "$APP" \
        -ov -format UDZO "$OUT/uDeck-$VERSION.dmg"
fi

# A zip, and nothing unpacked left behind. ditto rather than zip(1): it keeps the
# symlinks and extended attributes a signed bundle is made of, and a copy that
# loses them will not launch.
if [ "$MAKE_ZIP" = "1" ]; then
    ZIP="${APP%.app}-$VERSION.zip"
    echo "==> Zipping $ZIP"
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
    rm -rf "$APP"
    trap - EXIT INT TERM
    echo "==> Done: $ZIP"
    exit 0
fi

echo "==> Done: $APP"
