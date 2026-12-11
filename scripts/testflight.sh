#!/usr/bin/env bash
# Build GymLog for the App Store and upload it to TestFlight (same key and method as PingMe's script).
#   bash scripts/testflight.sh <build number>     (must be higher than the last upload)
# Needs ~/.pingme-keys/AuthKey_<id>.p8 (App Store Connect API key) and the GymLog app entry on App Store Connect.
# Set ASC_KEY_ID and ASC_ISSUER_ID in the environment (values: marketplace-watcher/mobile/scripts/testflight.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD="${1:?usage: testflight.sh <build number>}"
: "${ASC_KEY_ID:?set ASC_KEY_ID}" "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
KEY="$HOME/.pingme-keys/AuthKey_$ASC_KEY_ID.p8"
[ -f "$KEY" ] || { echo "missing $KEY" >&2; exit 1; }
OUT=build/testflight
APP="$OUT/GymLog.xcarchive/Products/Applications/GymLog.app"

xcodegen generate >/dev/null
rm -rf "$OUT"; mkdir -p "$OUT"
xcodebuild -project GymLog.xcodeproj -scheme GymLog -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/testflight-dd -archivePath "$OUT/GymLog.xcarchive" -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  CURRENT_PROJECT_VERSION="$BUILD" archive > "$OUT/archive.log" 2>&1 || { tail -30 "$OUT/archive.log"; exit 1; }

# Check the built app before anything leaves this Mac: every bundle carries this build number.
while IFS= read -r p; do
  [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$p")" = "$BUILD" ] || { echo "REFUSED: $p is not build $BUILD" >&2; exit 1; }
done < <(find "$APP" -name Info.plist -maxdepth 4 \( -path '*.app/Info.plist' -o -path '*.appex/Info.plist' \))
echo "checks OK: build $BUILD"

OPTS=$(mktemp)
cat > "$OPTS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>BDU36H5583</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$OUT/GymLog.xcarchive" -exportOptionsPlist "$OPTS" -exportPath "$OUT/export" \
  -allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  2>&1 | grep -E "Uploaded|EXPORT (SUCCEEDED|FAILED)|error:" | sort -u
echo "uploaded build $BUILD; Apple processes it in about 5 minutes"
