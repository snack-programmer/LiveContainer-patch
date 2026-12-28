#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "usage: $0 <PPSign source directory>" >&2
    exit 2
fi

PPSIGN_DIR="$1"
ENTITLEMENTS="$PPSIGN_DIR/PPSign/Supporting Files/PPSign.entitlements"

test -f patches/ppsign/0001-embedded-mode.patch
test -f patches/ppsign/0002-strip-restricted-entitlements.patch
test -f patches/ppsign/0003-livecontainer-memory-capabilities.patch
test -f patches/ppsign/0004-anisette-custom-client-info.patch
if [[ ! -f "$ENTITLEMENTS" ]]; then
    echo "PPSign.entitlements not found: $ENTITLEMENTS" >&2
    exit 1
fi
if grep -q "com.apple.developer.networking.networkextension" "$ENTITLEMENTS"; then
    echo "Restricted entitlement com.apple.developer.networking.networkextension found in $ENTITLEMENTS" >&2
    exit 1
fi
if grep -q "com.apple.developer.associated-domains" "$ENTITLEMENTS"; then
    echo "Restricted entitlement com.apple.developer.associated-domains found in $ENTITLEMENTS" >&2
    exit 1
fi
if grep -q "group.com.linkpass.ppsign" "$ENTITLEMENTS"; then
    echo "Forbidden App Group group.com.linkpass.ppsign found in $ENTITLEMENTS" >&2
    exit 1
fi
