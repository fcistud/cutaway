#!/bin/bash
# Makes the archive that goes to the App Store, without signing it: that happens as it's uploaded (ci_upload.sh).
# Signing here would ask Apple for a development certificate and a registered iPhone, which a new account doesn't have.
#   tools/ci_archive.sh OUT.xcarchive [build number]
set -euo pipefail
OUT=$1
BUILD=${2:-1}
cd "$(dirname "$0")/../ios"
xcodebuild -project Cutaway.xcodeproj -scheme Cutaway -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$OUT" CURRENT_PROJECT_VERSION="$BUILD" CODE_SIGNING_ALLOWED=NO archive 2>&1 \
  | tee archive.log | grep -E "error:|warning: unre|ARCHIVE" || true
grep -q "ARCHIVE SUCCEEDED" archive.log
# GLTFKit2 reads the size of the model files, and has no privacy manifest of its own to say so
cp ../tools/GLTFKit2.xcprivacy "$OUT/Products/Applications/Cutaway.app/Frameworks/GLTFKit2.framework/PrivacyInfo.xcprivacy"
