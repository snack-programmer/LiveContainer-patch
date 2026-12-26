#!/usr/bin/env bash
set -euo pipefail
test -f patches/ppsign/0001-embedded-mode.patch
test -f patches/ppsign/0002-strip-restricted-entitlements.patch
! grep -q "com.apple.developer.networking.networkextension" "$1/PPSign/Supporting Files/PPSign.entitlements"
! grep -q "com.apple.developer.associated-domains" "$1/PPSign/Supporting Files/PPSign.entitlements"
! grep -q "group.com.linkpass.ppsign" "$1/PPSign/Supporting Files/PPSign.entitlements"
