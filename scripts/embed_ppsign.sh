#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "usage: $0 <ppsign_ipa> <lc_app_path> <lc_source_dir> <dylibify_bin>" >&2
    exit 1
fi

PPSIGN_IPA="$1"
LC_APP="$2"
LC_SOURCE="$3"
DYLIBIFY_BIN="$4"

if [ ! -f "$PPSIGN_IPA" ]; then
    echo "PPSign IPA not found: $PPSIGN_IPA" >&2
    exit 1
fi
if [ ! -d "$LC_APP" ]; then
    echo "LiveContainer app not found: $LC_APP" >&2
    exit 1
fi
if [ ! -x "$DYLIBIFY_BIN" ]; then
    echo "dylibify not executable: $DYLIBIFY_BIN" >&2
    exit 1
fi
if ! command -v ldid >/dev/null 2>&1; then
    echo "ldid not found in PATH" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

unzip -q "$PPSIGN_IPA" -d "$TMP_DIR"
PPSIGN_APP="$TMP_DIR/Payload/PPSign.app"
if [ ! -d "$PPSIGN_APP" ]; then
    echo "PPSign.app not found in IPA: $PPSIGN_IPA" >&2
    exit 1
fi

FRAMEWORK="$LC_APP/Frameworks/PPSignApp.framework"
rm -rf "$FRAMEWORK"
mkdir -p "$(dirname "$FRAMEWORK")"
ditto "$PPSIGN_APP" "$FRAMEWORK"
rm -rf "$FRAMEWORK/PlugIns"

"$DYLIBIFY_BIN" "$FRAMEWORK/PPSign" "$FRAMEWORK/PPSign.dylib"
if [ ! -f "$FRAMEWORK/PPSign.dylib" ]; then
    echo "dylibify did not produce PPSign.dylib" >&2
    exit 1
fi
rm -f "$FRAMEWORK/PPSign"
mv "$FRAMEWORK/PPSign.dylib" "$FRAMEWORK/PPSign"
ldid -S"" "$FRAMEWORK/PPSign"

if ! file "$FRAMEWORK/PPSign" | grep -q "dynamically linked shared library"; then
    echo "PPSign binary is not a dylib after dylibify" >&2
    exit 1
fi

cp "$LC_SOURCE/.github/ppsign/LCAppInfo.plist" "$FRAMEWORK/LCAppInfo.plist"

rm -rf "$LC_APP/Frameworks/SideStoreSupport.framework"
rm -rf "$LC_APP/Frameworks/SideStoreApp.framework"
rm -rf "$LC_APP/Frameworks/SideStore.framework"
rm -rf "$LC_APP/PlugIns/LiveWidgetExtension.appex"

PLIST="$LC_APP/Info.plist"
if [ -f "$PLIST" ]; then
    if /usr/libexec/PlistBuddy -c "Print :ALTAppGroups" "$PLIST" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Delete :ALTAppGroups" "$PLIST"
    fi
    if /usr/libexec/PlistBuddy -c "Print :INIntentsSupported" "$PLIST" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Delete :INIntentsSupported" "$PLIST"
    fi
    if /usr/libexec/PlistBuddy -c "Print :NSUserActivityTypes" "$PLIST" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Delete :NSUserActivityTypes" "$PLIST"
    fi
    url_type_count="$(plutil -convert json -o - "$PLIST" | jq '.CFBundleURLTypes // [] | length')"
    if [ "$url_type_count" -gt 0 ]; then
        for ((index = url_type_count - 1; index >= 0; index--)); do
            url_name="$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:$index:CFBundleURLName" "$PLIST" 2>/dev/null || true)"
            url_schemes="$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:$index:CFBundleURLSchemes" "$PLIST" 2>/dev/null || true)"
            if printf '%s\n%s\n' "$url_name" "$url_schemes" | grep -qE "sidestore"; then
                /usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes:$index" "$PLIST"
            fi
        done
    fi
fi

echo "Embedded PPSignApp.framework:"
du -sh "$FRAMEWORK"
find "$FRAMEWORK" -maxdepth 1 -mindepth 1 -print | sort
if [ -d "$FRAMEWORK/Frameworks" ]; then
    find "$FRAMEWORK/Frameworks" -maxdepth 2 -print | sort
fi
