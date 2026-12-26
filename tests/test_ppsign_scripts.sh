#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

PASSED=0
FAILED=0

run_test() {
    local name="$1"
    shift
    if "$@"; then
        echo "PASS: $name"
        PASSED=$((PASSED + 1))
    else
        echo "FAIL: $name"
        FAILED=$((FAILED + 1))
    fi
}

make_framework_plist() {
    cat > "$1/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.linkpass.ppsign</string>
</dict>
</plist>
EOF
}

make_lc_appinfo() {
    cat > "$1" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>LCContainers</key>
    <array>
        <dict>
            <key>folderName</key>
            <string>8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B</string>
            <key>isolateAppGroup</key>
            <false/>
            <key>name</key>
            <string>PPSign</string>
        </dict>
    </array>
    <key>LCDataUUID</key>
    <string>8F3F2E1A-6B7C-4D5E-9A0B-1C2D3E4F5A6B</string>
    <key>dontSign</key>
    <true/>
    <key>dontInjectTweakLoader</key>
    <true/>
    <key>dontLoadTweakLoader</key>
    <true/>
    <key>fixFilePickerNew</key>
    <true/>
    <key>fixLocalNotification</key>
    <true/>
</dict>
</plist>
EOF
}

make_lc_info_plist() {
    cat > "$1" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>ppsign</string>
                <string>feather</string>
            </array>
        </dict>
    </array>
    <key>LSApplicationQueriesSchemes</key>
    <array>
        <string>ppsign</string>
        <string>feather</string>
        <string>localdevvpn</string>
        <string>tg</string>
        <string>sidestore</string>
        <string>livecontainer</string>
    </array>
    <key>BGTaskSchedulerPermittedIdentifiers</key>
    <array>
        <string>com.linkpass.ppsign.background.download</string>
        <string>com.linkpass.ppsign.background.download.continued</string>
        <string>com.linkpass.ppsign.background.refresh</string>
    </array>
    <key>UIBackgroundModes</key>
    <array>
        <string>download</string>
    </array>
</dict>
</plist>
EOF
}

make_valid_ipa() {
    local ipa_path="$1"
    local include_binary="${2:-true}"
    local work="$TMP_ROOT/ipa-build"
    rm -rf "$work"
    mkdir -p "$work/Payload/LiveContainer.app/Frameworks/PPSignApp.framework/Frameworks/OpenSSL.framework"
    mkdir -p "$work/Payload/LiveContainer.app/Frameworks/PPSignApp.framework/Frameworks"
    mkdir -p "$work/Payload/LiveContainer.app/Frameworks/LiveContainerSwiftUI.framework"
    mkdir -p "$work/Payload/LiveContainer.app/PlugIns/LaunchAppExtension.appex"
    mkdir -p "$work/Payload/LiveContainer.app/PlugIns/LiveProcess.appex"
    mkdir -p "$work/Payload/LiveContainer.app/PlugIns/ShareExtension.appex"

    local app="$work/Payload/LiveContainer.app"
    local fw="$app/Frameworks/PPSignApp.framework"
    make_framework_plist "$fw"
    make_lc_appinfo "$fw/LCAppInfo.plist"
    make_lc_info_plist "$app/Info.plist"

    printf 'int ppsign_fixture;\n' > "$work/ppsign.c"
    cc -dynamiclib -o "$fw/PPSign" "$work/ppsign.c"
    printf 'openssl' > "$fw/Frameworks/OpenSSL.framework/OpenSSL"
    printf 'swift-span' > "$fw/Frameworks/libswiftCompatibilitySpan.dylib"

    printf 'builtinPPSign' > "$app/Frameworks/TweakLoader.dylib"
    printf 'builtinPPSign PPSignApp.framework Documents/PPSign feather://export-certificate' > "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
    printf 'builtinPPSign' > "$app/PlugIns/ShareExtension.appex/ShareExtension"
    printf 'ppsign feather' > "$app/PlugIns/LaunchAppExtension.appex/LaunchAppExtension"

    if [[ "$include_binary" == "true" ]]; then
        printf 'LiveContainer fixture binary' > "$app/LiveContainer"
    fi

    rm -f "$ipa_path"
    (cd "$work" && zip -qr "$ipa_path" Payload)
}

test_ipa_accepts_complete_fixture() {
    local ipa="$TMP_ROOT/valid.ipa"
    make_valid_ipa "$ipa" true
    bash "$REPO_ROOT/scripts/verify_ppsign_ipa.sh" "$ipa" > "$TMP_ROOT/valid.log" 2>&1
}

test_ipa_rejects_missing_host_binary() {
    local ipa="$TMP_ROOT/missing-binary.ipa"
    make_valid_ipa "$ipa" false
    local log="$TMP_ROOT/missing-binary.log"
    if bash "$REPO_ROOT/scripts/verify_ppsign_ipa.sh" "$ipa" > "$log" 2>&1; then
        cat "$log"
        return 1
    fi
    if ! grep -Fq "Payload/LiveContainer.app/LiveContainer missing" "$log"; then
        cat "$log"
        return 1
    fi
}

make_source_fixture() {
    local dir="$1"
    local files=(
        "LiveContainer/LCBootstrap.m|isPPSign ppsSignExist PPSIGN_EMBEDDED setenv(\"PPSIGN_EMBEDDED\", \"1\", 1) builtinPPSign Frameworks/PPSignApp.framework stringByAppendingPathComponent:@\"PPSign\" Library/Application Support"
        "LiveContainer/utils.h|isPPSign ppsSignExist"
        "LiveContainerSwiftUI/Models/BuiltInPPSignAppInfo.swift|BuiltInPPSignAppInfo builtInPPSign"
        "LiveContainerSwiftUI/Views/AppList/LCAppListView.swift|builtInPPSign"
        "LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift|openPPSign requestCertificateExportFromPPSign"
        "TweakLoader/UIKit+GuestHooks.m|LCOpenPPSignURL LCInstallPPSignReturnButton isPPSign"
        "ShareExtension/ShareModels.swift|isBuiltInPPSign"
        "ShareExtension/ShareExtensionViewModel.swift|isBuiltInPPSign builtinPPSign"
        "LaunchAppExtension/LaunchAppIntent.swift|builtinPPSign"
        "Resources/Localizable.xcstrings|lc.settings.importCertFromBuiltinPPSign"
        "LiveContainer/LCSharedUtils.m|handleCertificateImportURL"
        "LiveContainer/LCSharedUtils.h|handleCertificateImportURL"
    )
    local entry path content
    for entry in "${files[@]}"; do
        path="${entry%%|*}"
        content="${entry#*|}"
        mkdir -p "$dir/$(dirname "$path")"
        printf '%s\n' "$content" > "$dir/$path"
    done
    for path in \
        LiveContainerSwiftUI/Utilities/LCUtils.h \
        LiveContainerSwiftUI/Models/LCContainer.swift \
        LiveContainerSwiftUI/Models/LCStorageManagementModel.swift \
        LiveContainerSwiftUI/Views/LCTabView.swift \
        LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift \
        LiveContainerSwiftUI/Views/Settings/DataManagement/LCDataManagementView.swift \
        LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementSections.swift; do
        mkdir -p "$dir/$(dirname "$path")"
        : > "$dir/$path"
    done
    mkdir -p "$dir/LiveProcess" "$dir/LiveContainer.xcodeproj"
    : > "$dir/LiveProcess/main.m"
    : > "$dir/LiveContainer.xcodeproj/project.pbxproj"
}

test_source_check_accepts_complete_fixture() {
    local dir="$TMP_ROOT/source-valid"
    make_source_fixture "$dir"
    bash "$REPO_ROOT/scripts/verify_ppsign_ipa.sh" --source "$dir" > "$TMP_ROOT/source-valid.log" 2>&1
}

test_source_check_requires_every_multi_file_pattern() {
    local dir="$TMP_ROOT/source-missing-one"
    make_source_fixture "$dir"
    printf 'no handle pattern here\n' > "$dir/LiveContainer/LCSharedUtils.h"
    local log="$TMP_ROOT/source-missing-one.log"
    if bash "$REPO_ROOT/scripts/verify_ppsign_ipa.sh" --source "$dir" > "$log" 2>&1; then
        cat "$log"
        return 1
    fi
    if ! grep -Fq "LCSharedUtils.h" "$log"; then
        cat "$log"
        return 1
    fi
}

test_source_check_requires_both_share_models_files() {
    local dir="$TMP_ROOT/source-missing-share-models"
    make_source_fixture "$dir"
    printf 'no builtin marker here\n' > "$dir/ShareExtension/ShareModels.swift"
    local log="$TMP_ROOT/source-missing-share-models.log"
    if bash "$REPO_ROOT/scripts/verify_ppsign_ipa.sh" --source "$dir" > "$log" 2>&1; then
        cat "$log"
        return 1
    fi
    if ! grep -Fq "ShareModels.swift" "$log"; then
        cat "$log"
        return 1
    fi
}

test_patch_check_accepts_valid_entitlements() {
    local dir="$TMP_ROOT/ppsign-valid"
    mkdir -p "$dir/PPSign/Supporting Files"
    cat > "$dir/PPSign/Supporting Files/PPSign.entitlements" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>get-task-allow</key>
    <false/>
</dict>
</plist>
EOF
    (cd "$REPO_ROOT" && bash scripts/check_ppsign_patches.sh "$dir") > "$TMP_ROOT/patch-valid.log" 2>&1
}

test_patch_check_rejects_missing_entitlements() {
    local dir="$TMP_ROOT/ppsign-missing"
    mkdir -p "$dir/PPSign"
    local log="$TMP_ROOT/patch-missing.log"
    if (cd "$REPO_ROOT" && bash scripts/check_ppsign_patches.sh "$dir") > "$log" 2>&1; then
        cat "$log"
        return 1
    fi
    if ! grep -Fq "PPSign.entitlements not found" "$log"; then
        cat "$log"
        return 1
    fi
}

run_test "IPA verification accepts complete fixture" test_ipa_accepts_complete_fixture
run_test "IPA verification rejects missing LiveContainer binary" test_ipa_rejects_missing_host_binary
run_test "Source verification accepts complete fixture" test_source_check_accepts_complete_fixture
run_test "Source verification checks every file in multi-file assertion" test_source_check_requires_every_multi_file_pattern
run_test "Source verification checks both ShareModels and ViewModel" test_source_check_requires_both_share_models_files
run_test "Patch check accepts valid entitlements" test_patch_check_accepts_valid_entitlements
run_test "Patch check rejects missing entitlements" test_patch_check_rejects_missing_entitlements

if ruby "$SCRIPT_DIR/test_ppsign_sources.rb"; then
    :
else
    FAILED=$((FAILED + 1))
fi

echo "Script regression checks: $PASSED passed, $FAILED failed"
exit $((FAILED == 0 ? 0 : 1))
