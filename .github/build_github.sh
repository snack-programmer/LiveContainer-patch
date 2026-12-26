#!/usr/bin/env bash
set -euo pipefail

: "${scheme:=LiveContainer}"
: "${archive_path:?archive_path is required}"
: "${PPSIGN_IPA:?PPSIGN_IPA is required}"

if [ ! -f "$PPSIGN_IPA" ]; then
    echo "PPSign IPA not found: $PPSIGN_IPA" >&2
    exit 1
fi
if [ ! -d "$archive_path.xcarchive/Products/Applications" ]; then
    echo "LiveContainer archive not found: $archive_path.xcarchive" >&2
    exit 1
fi

if [ ! -x ./dylibify ]; then
    curl -fL -o dylibify https://github.com/LiveContainer/dylibify/releases/download/1.0/dylibify
    chmod +x dylibify
fi
if ! command -v ldid >/dev/null 2>&1; then
    brew install ldid
fi

rm -rf Payload
rm -f "$scheme+PPSign.ipa"
mv "$archive_path.xcarchive/Products/Applications" Payload

bash scripts/embed_ppsign.sh "$PPSIGN_IPA" Payload/LiveContainer.app . ./dylibify

rm -rf Payload/LiveContainer.app/_CodeSignature
find Payload -type d -name ".zsign_cache" -prune -exec rm -rf {} +

zip -r "$scheme+PPSign.ipa" Payload -x "._*" -x ".DS_Store" -x "__MACOSX"
