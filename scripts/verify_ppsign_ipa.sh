#!/usr/bin/env bash
set -euo pipefail

MODE=""
TARGET=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source)
            if [[ $# -lt 2 ]]; then
                echo "--source requires a directory argument" >&2
                exit 2
            fi
            if [[ -n "$MODE" ]]; then
                echo "Only one target may be specified" >&2
                exit 2
            fi
            MODE="source"
            TARGET="$2"
            shift 2
            ;;
        *)
            if [[ "$1" == -* ]]; then
                echo "Unknown argument: $1" >&2
                exit 2
            fi
            if [[ -n "$MODE" ]]; then
                echo "Only one target may be specified" >&2
                exit 2
            fi
            MODE="ipa"
            TARGET="$1"
            shift
            ;;
    esac
done

if [[ -z "$MODE" ]]; then
    echo "Usage: $0 --source <dir> | $0 <ipa_path>" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

failed=0

fail() {
    echo "FAIL: $*" >&2
    failed=1
}

check_source() {
    local pattern="$1"
    shift
    if [[ $# -eq 0 ]]; then
        fail "pattern '$pattern' has no target files"
        return
    fi
    local file
    for file in "$@"; do
        if ! grep -Fq -- "$pattern" "$file" 2>/dev/null; then
            fail "pattern '$pattern' not found in: $file"
        fi
    done
}

check_source_mode() {
    local dir="$1"
    if [[ ! -d "$dir" ]]; then
        echo "Source directory not found: $dir" >&2
        exit 2
    fi
    dir="$(cd "$dir" && pwd)"
    local orig_dir="$PWD"
    cd "$dir"
    check_source "isPPSign" LiveContainer/LCBootstrap.m
    check_source "isPPSign" LiveContainer/utils.h
    check_source "ppsSignExist" LiveContainer/LCBootstrap.m
    check_source "ppsSignExist" LiveContainer/utils.h
    check_source "PPSIGN_EMBEDDED" LiveContainer/LCBootstrap.m
    check_source 'setenv("PPSIGN_EMBEDDED", "1", 1)' LiveContainer/LCBootstrap.m
    check_source "builtinPPSign" LiveContainer/LCBootstrap.m
    check_source "Frameworks/PPSignApp.framework" LiveContainer/LCBootstrap.m
    check_source 'stringByAppendingPathComponent:@"PPSign"' LiveContainer/LCBootstrap.m
    check_source "Library/Application Support" LiveContainer/LCBootstrap.m
    check_source "BuiltInPPSignAppInfo" LiveContainerSwiftUI/Models/BuiltInPPSignAppInfo.swift
    check_source "builtInPPSign" LiveContainerSwiftUI/Models/BuiltInPPSignAppInfo.swift LiveContainerSwiftUI/Views/AppList/LCAppListView.swift
    check_source "openPPSign" LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift
    check_source "LCOpenPPSignURL" TweakLoader/UIKit+GuestHooks.m
    check_source "LCInstallPPSignReturnButton" TweakLoader/UIKit+GuestHooks.m
    check_source "isPPSign" TweakLoader/UIKit+GuestHooks.m
    check_source "isBuiltInPPSign" ShareExtension/ShareModels.swift ShareExtension/ShareExtensionViewModel.swift
    check_source "builtinPPSign" ShareExtension/ShareExtensionViewModel.swift LaunchAppExtension/LaunchAppIntent.swift
    check_source "requestCertificateExportFromPPSign" LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift
    check_source "handleCertificateImportURL" LiveContainer/LCSharedUtils.m LiveContainer/LCSharedUtils.h
    check_source "lc.settings.importCertFromBuiltinPPSign" Resources/Localizable.xcstrings
    if grep -Eq "BuiltInSideStoreAppInfo|builtinSideStore|sideStoreExist|isSideStore" \
        LiveContainer/LCBootstrap.m LiveContainer/utils.h \
        LiveContainerSwiftUI/Utilities/LCUtils.h LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift \
        TweakLoader/UIKit+GuestHooks.m \
        LiveContainerSwiftUI/Models/LCContainer.swift LiveContainerSwiftUI/Models/LCStorageManagementModel.swift \
        LiveContainerSwiftUI/Views/AppList/LCAppListView.swift LiveContainerSwiftUI/Views/LCTabView.swift \
        LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift \
        LiveContainerSwiftUI/Views/Settings/DataManagement/LCDataManagementView.swift \
        LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementSections.swift; then
        fail "legacy built-in SideStore code still present in source"
    fi
    if [[ -d SideStoreSupport ]]; then
        fail "SideStoreSupport directory still present"
    fi
    if grep -Eq "SideStoreSupport" LiveContainer.xcodeproj/project.pbxproj; then
        fail "SideStoreSupport reference still present in pbxproj"
    fi
    if grep -Rq "SideStoreSupport" LiveProcess; then
        fail "SideStoreSupport reference still present in LiveProcess"
    fi
    if [[ -e LiveContainerSwiftUI/Models/BuiltInSideStoreAppInfo.swift ]]; then
        fail "BuiltInSideStoreAppInfo.swift still present"
    fi
    if [[ -e LiveProcess/SideStoreLiveProcessHandler.m ]]; then
        fail "SideStoreLiveProcessHandler.m still present"
    fi
    if [[ -d .github/sidelc ]]; then
        fail ".github/sidelc directory still present"
    fi
    cd "$orig_dir"
}

check_binary_string() {
    local pattern="$1"
    local file="$2"
    if [[ ! -f "$file" ]]; then
        fail "binary missing: $file"
        return
    fi
    if ! grep -aFq -- "$pattern" "$file"; then
        fail "pattern '$pattern' not found in binary: $file"
    fi
}

plist_raw() {
    plutil -extract "$1" raw -o - "$2" 2>/dev/null || true
}

check_ipa_mode() {
    local ipa="$1"
    if [[ ! -f "$ipa" ]]; then
        echo "FAIL: IPA not found: $ipa" >&2
        exit 1
    fi

    if ! unzip -t "$ipa" >/dev/null 2>&1; then
        fail "IPA is not a valid zip archive: $ipa"
        return
    fi

    WORK_DIR="$(mktemp -d)"
    trap 'rm -rf "${WORK_DIR:-}"' EXIT
    if ! unzip -q "$ipa" -d "$WORK_DIR"; then
        fail "Failed to extract IPA: $ipa"
        return
    fi

    local app="$WORK_DIR/Payload/LiveContainer.app"
    if [[ ! -d "$app" ]]; then
        fail "Payload/LiveContainer.app missing from IPA"
        return
    fi

    local fw="$app/Frameworks/PPSignApp.framework"
    local fw_plist="$fw/Info.plist"
    local lc_appinfo="$fw/LCAppInfo.plist"

    if [[ ! -f "$fw_plist" ]]; then
        fail "Frameworks/PPSignApp.framework/Info.plist missing"
    else
        local bid
        bid="$(plist_raw CFBundleIdentifier "$fw_plist")"
        if [[ "$bid" != "com.linkpass.ppsign" ]]; then
            fail "PPSignApp.framework/Info.plist CFBundleIdentifier expected com.linkpass.ppsign, got '$bid'"
        fi
    fi

    if [[ ! -f "$lc_appinfo" ]]; then
        fail "Frameworks/PPSignApp.framework/LCAppInfo.plist missing"
    else
        local key val
        for key in dontSign dontInjectTweakLoader dontLoadTweakLoader fixFilePickerNew fixLocalNotification; do
            val="$(plist_raw "$key" "$lc_appinfo")"
            if [[ "$val" != "true" ]]; then
                fail "LCAppInfo.plist $key expected true, got '$val'"
            fi
        done
        local data_uuid
        data_uuid="$(plist_raw LCDataUUID "$lc_appinfo")"
        if [[ "$data_uuid" != "8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B" ]]; then
            fail "LCAppInfo.plist LCDataUUID expected 8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B, got '$data_uuid'"
        fi
        if ! plutil -convert json -o - "$lc_appinfo" 2>/dev/null | \
            jq -e '[.LCContainers[]? | select(.folderName == "8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B")] | length >= 1' >/dev/null 2>&1; then
            fail "LCAppInfo.plist LCContainers missing folderName 8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B"
        fi
    fi

    if [[ ! -f "$fw/PPSign" ]]; then
        fail "PPSignApp.framework/PPSign binary missing"
    elif ! file "$fw/PPSign" | grep -q "dynamically linked shared library"; then
        fail "PPSignApp.framework/PPSign is not a dylib"
    fi
    if [[ ! -f "$fw/Frameworks/OpenSSL.framework/OpenSSL" ]]; then
        fail "PPSignApp.framework/Frameworks/OpenSSL.framework/OpenSSL missing"
    fi
    if [[ ! -f "$fw/Frameworks/libswiftCompatibilitySpan.dylib" ]]; then
        fail "PPSignApp.framework/Frameworks/libswiftCompatibilitySpan.dylib missing"
    fi

    if [[ -e "$fw/PlugIns/PPSignWidgetExtensionExtension.appex" || -e "$fw/PlugIns" ]]; then
        fail "PPSignApp.framework must not contain PlugIns (found $fw/PlugIns)"
    fi
    local expected_appex="LaunchAppExtension.appex LiveProcess.appex ShareExtension.appex"
    local actual_appex
    actual_appex="$(find "$app/PlugIns" -maxdepth 1 -mindepth 1 -name '*.appex' -exec basename {} \; 2>/dev/null | sort | tr '\n' ' ' | sed 's/ $//')"
    if [[ "$actual_appex" != "$expected_appex" ]]; then
        fail "LC PlugIns appex set expected '$expected_appex', got '$actual_appex'"
    fi

    local name
    for name in SideStoreApp.framework SideStoreSupport.framework SideStore.framework LiveWidgetExtension.appex BundledDDI StikDebugApp.framework StikJIT.framework StikJITHeadless.framework; do
        if find "$app" -name "$name" -print -quit 2>/dev/null | grep -q .; then
            fail "Forbidden legacy artifact found in IPA: $name"
        fi
    done

    local lc_plist="$app/Info.plist"
    if [[ ! -f "$lc_plist" ]]; then
        fail "Payload/LiveContainer.app/Info.plist missing"
    else
        local json
        json="$(plutil -convert json -o - "$lc_plist")"
        local scheme
        for scheme in ppsign feather; do
            if ! jq -e --arg s "$scheme" '[.CFBundleURLTypes[]?.CFBundleURLSchemes[]?] | index($s) != null' >/dev/null <<< "$json"; then
                fail "LC Info.plist CFBundleURLTypes missing scheme '$scheme'"
            fi
        done
        local query
        for query in ppsign feather localdevvpn tg sidestore livecontainer; do
            if ! jq -e --arg s "$query" '.LSApplicationQueriesSchemes | index($s) != null' >/dev/null <<< "$json"; then
                fail "LC Info.plist LSApplicationQueriesSchemes missing '$query'"
            fi
        done
        local bgid
        for bgid in com.linkpass.ppsign.background.download com.linkpass.ppsign.background.download.continued com.linkpass.ppsign.background.refresh; do
            if ! jq -e --arg s "$bgid" '.BGTaskSchedulerPermittedIdentifiers | index($s) != null' >/dev/null <<< "$json"; then
                fail "LC Info.plist BGTaskSchedulerPermittedIdentifiers missing '$bgid'"
            fi
        done
        if ! jq -e '.UIBackgroundModes | index("download") != null' >/dev/null <<< "$json"; then
            fail "LC Info.plist UIBackgroundModes missing 'download'"
        fi
        local key
        for key in ALTAppGroups INIntentsSupported NSUserActivityTypes; do
            if jq -e --arg k "$key" 'has($k)' >/dev/null <<< "$json"; then
                fail "LC Info.plist must not contain key '$key'"
            fi
        done
    fi

    local entitlements="$REPO_DIR/entitlements.xml"
    local xcconfig="$REPO_DIR/xcconfigs/Global.xcconfig"
    if [[ ! -f "$entitlements" ]]; then
        fail "Source entitlements.xml missing"
    else
        if ! plutil -lint "$entitlements" >/dev/null 2>&1; then
            fail "entitlements.xml is not a valid plist"
        fi
        if grep -Eq "networkextension|associated-domains" "$entitlements"; then
            fail "entitlements.xml contains restricted entitlements (networkextension or associated-domains)"
        fi
        if grep -Eq "group\.com\.linkpass\.ppsign" "$entitlements"; then
            fail "entitlements.xml must not contain group.com.linkpass.ppsign"
        fi
        for pattern in "com.apple.developer.kernel.increased-memory-limit" "keychain-access-groups" "com.apple.security.application-groups"; do
            if ! grep -Fq -- "$pattern" "$entitlements"; then
                fail "entitlements.xml missing '$pattern'"
            fi
        done
    fi
    if [[ ! -f "$xcconfig" ]]; then
        fail "Source xcconfigs/Global.xcconfig missing"
    else
        if grep -Eq "networkextension|associated-domains" "$xcconfig"; then
            fail "Global.xcconfig contains restricted entitlements (networkextension or associated-domains)"
        fi
        if ! grep -Eq '^APP_GROUP_SIDESTORE[[:space:]]*=' "$xcconfig"; then
            fail "Global.xcconfig missing APP_GROUP_SIDESTORE"
        fi
        if ! grep -Eq '^APP_GROUP_ALTSTORE[[:space:]]*=' "$xcconfig"; then
            fail "Global.xcconfig missing APP_GROUP_ALTSTORE"
        fi
    fi
    if [[ -f "$entitlements" ]]; then
        if ! grep -Fq -- '$(APP_GROUP_SIDESTORE)' "$entitlements"; then
            fail "entitlements.xml missing \$(APP_GROUP_SIDESTORE)"
        fi
        if ! grep -Fq -- '$(APP_GROUP_ALTSTORE)' "$entitlements"; then
            fail "entitlements.xml missing \$(APP_GROUP_ALTSTORE)"
        fi
    fi

    local lc_bin="$app/LiveContainer"
    if [[ ! -f "$lc_bin" ]]; then
        fail "Payload/LiveContainer.app/LiveContainer missing"
    else
        local codesign_out
        codesign_out="$(codesign -d --entitlements :- "$lc_bin" 2>&1 || true)"
        if printf '%s' "$codesign_out" | grep -qiE "not signed|no signature"; then
            echo "NOTE: LiveContainer binary has no code signature; skipped codesign entitlements check"
        elif printf '%s' "$codesign_out" | grep -qiE "networkextension|associated-domains"; then
            fail "Signed LiveContainer entitlements contain networkextension or associated-domains"
        fi
    fi

    local tweakloader_bin="$app/Frameworks/TweakLoader.dylib"
    local swiftui_bin="$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
    local share_bin="$app/PlugIns/ShareExtension.appex/ShareExtension"
    local launch_bin="$app/PlugIns/LaunchAppExtension.appex/LaunchAppExtension"

    check_binary_string "builtinPPSign" "$tweakloader_bin"
    check_binary_string "builtinPPSign" "$swiftui_bin"
    check_binary_string "PPSignApp.framework" "$swiftui_bin"
    check_binary_string "Documents/PPSign" "$swiftui_bin"
    check_binary_string "feather://export-certificate" "$swiftui_bin"
    check_binary_string "builtinPPSign" "$share_bin"
    check_binary_string "ppsign" "$launch_bin"
    check_binary_string "feather" "$launch_bin"
}

if [[ "$MODE" == "source" ]]; then
    check_source_mode "$TARGET"
    if [[ "$failed" -ne 0 ]]; then
        echo "Source verification failed" >&2
        exit 1
    fi
    echo "Source verification passed"
else
    check_ipa_mode "$TARGET"
    if [[ "$failed" -ne 0 ]]; then
        echo "IPA verification failed" >&2
        exit 1
    fi
    echo "IPA verification passed: $TARGET"
fi
