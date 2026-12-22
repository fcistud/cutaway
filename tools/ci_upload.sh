#!/bin/bash
# Signs an archive for the App Store, with a certificate Apple keeps, and uploads it to TestFlight.
#   TEAM_ID=… ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_KEY_P8=… tools/ci_upload.sh IN.xcarchive
set -euo pipefail
ARCHIVE=$1
missing=0
for v in TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do
  if [ -z "${!v:-}" ]; then echo "::error::The secret $v isn't set. Add it under Settings > Secrets and variables > Actions."; missing=1; fi
done
[ $missing = 0 ] || exit 1

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
printf '%s\n' "$ASC_KEY_P8" > "$WORK/AuthKey.p8"
/usr/libexec/PlistBuddy -c "Add :method string app-store-connect" -c "Add :destination string upload" \
  -c "Add :signingStyle string automatic" -c "Add :teamID string $TEAM_ID" "$WORK/ExportOptions.plist" > /dev/null
ok=0
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$WORK/ExportOptions.plist" -exportPath "$WORK/export" \
  -allowProvisioningUpdates -authenticationKeyPath "$WORK/AuthKey.p8" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" > upload.log 2>&1 || ok=$?
grep -E "error|Uploaded|Upload succeeded|EXPORT" upload.log | tail -20 || true
[ $ok = 0 ] && { echo "Uploaded. TestFlight shows it after Apple has processed it, usually within half an hour."; exit 0; }

# what usually goes wrong, in plain words
if grep -q "Cloud signing permission error\|cloud-managed distribution" upload.log; then
  echo "::error::The App Store Connect API key needs the Admin role. Make a new key with Access: Admin (Users and Access > Integrations), and change ASC_KEY_ID and ASC_KEY_P8."
elif grep -q "Error Downloading App Information\|No suitable application records\|could not find.*app" upload.log; then
  echo "::error::There's no app with this bundle ID in App Store Connect yet. Create it there first (Apps > + > New App)."
elif grep -q "bundle version must be higher\|already been used" upload.log; then
  echo "::error::A build with this number is already there. Run the workflow again: each run has a new number."
elif grep -qi "agreement" upload.log; then
  echo "::error::Apple wants an agreement accepted first. Sign in at developer.apple.com/account and look for a notice at the top."
fi
exit "$ok"
