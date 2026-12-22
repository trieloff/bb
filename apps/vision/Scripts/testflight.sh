#!/bin/zsh
# Archives bb Vision, checks the package and uploads it to App Store Connect,
# which offers it in TestFlight once processed. README.md has the setup.
#
#   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh [--no-upload] ios|visionos
#
# iPhone and iPad get one package, Apple Vision Pro another.
# The App Store Connect API key is read from
# ~/.appstoreconnect/private_keys/AuthKey_<id>.p8, or from ASC_KEY_PATH.
# BUILD_NUMBER sets the build number (default: the UTC time, so each upload is
# newer than the last). --no-upload stops after the checks and keeps the package.
set -euo pipefail

cd "${0:A:h:h}"
upload=true
[[ "${1:-}" == --no-upload ]] && { upload=false; shift; }
type="${1:-}"
case "$type" in
  ios) platform=iOS ;;
  visionos) platform=visionOS ;;
  *) print -u2 "Name the platform: Scripts/testflight.sh [--no-upload] ios|visionos"; exit 1 ;;
esac
[[ -f Config/Local.xcconfig ]] || { print -u2 "Write Config/Local.xcconfig first; see README.md."; exit 1; }
if $upload; then
  : "${ASC_KEY_ID:?set ASC_KEY_ID to the App Store Connect API key that uploads}"
  : "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
fi

xcodegen generate --quiet
work="$(mktemp -d "${TMPDIR:-/tmp}/bb-vision.XXXXXX")"
trap 'rm -rf "$work"' EXIT
build_number="${BUILD_NUMBER:-$(date -u +%y%m%d%H%M)}"
# The xcodebuild on PATH may be a wrapper for simulators; an archive uses none.
xcodebuild=/usr/bin/xcodebuild

setting() { sed -nE "s/^$1 *= *(.*[^ ]) *$/\1/p" Config/Local.xcconfig | tail -1; }
bundle_id="$(setting BB_VISION_BUNDLE_ID)"
team="$(setting DEVELOPMENT_TEAM)"
profile="$(setting BB_VISION_PROFILE)"
[[ -n "$bundle_id" && -n "$team" && -n "$profile" ]] || {
  print -u2 "Config/Local.xcconfig needs BB_VISION_BUNDLE_ID, DEVELOPMENT_TEAM and BB_VISION_PROFILE."
  exit 1
}

"$xcodebuild" -project BBVision.xcodeproj -scheme BBVision -configuration Release \
  -destination "generic/platform=$platform" -derivedDataPath "$work/dd" \
  -archivePath "$work/BBVision.xcarchive" -quiet \
  CURRENT_PROJECT_VERSION="$build_number" CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Apple Distribution" PROVISIONING_PROFILE_SPECIFIER="$profile" archive

plutil -create xml1 "$work/export.plist"
plutil -insert method -string app-store-connect "$work/export.plist"
plutil -insert destination -string export "$work/export.plist"
plutil -insert teamID -string "$team" "$work/export.plist"
plutil -insert signingStyle -string manual "$work/export.plist"
plutil -insert signingCertificate -string "Apple Distribution" "$work/export.plist"
plutil -insert manageAppVersionAndBuildNumber -bool false "$work/export.plist"
/usr/libexec/PlistBuddy -c "Add :provisioningProfiles dict" \
  -c "Add :provisioningProfiles:$bundle_id string $profile" "$work/export.plist"
"$xcodebuild" -exportArchive -archivePath "$work/BBVision.xcarchive" \
  -exportOptionsPlist "$work/export.plist" -exportPath "$work/export" -quiet
package="$(print -r -- "$work"/export/*.ipa(N[1]))"
[[ -n "$package" ]] || { print -u2 "The export made no package."; exit 1; }

# The package must be the one App Store Connect expects.
unzip -q "$package" -d "$work/package"
app="$(print -r -- "$work"/package/Payload/*.app(N[1]))"
codesign --verify --deep --strict "$app"
info() { plutil -extract "$1" raw "$app/Info.plist"; }
[[ "$(info CFBundleIdentifier)" == "$bundle_id" ]] || { print -u2 "The package isn't $bundle_id."; exit 1; }
[[ "$(info CFBundleVersion)" == "$build_number" ]] || { print -u2 "The package isn't build $build_number."; exit 1; }
codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist" 2>/dev/null
entitlement() { /usr/libexec/PlistBuddy -c "Print :$1" "$work/entitlements.plist" 2>/dev/null; }
[[ "$(entitlement beta-reports-active)" == true && "$(entitlement get-task-allow)" != true ]] \
  || { print -u2 "The package isn't signed for App Store distribution."; exit 1; }

if ! $upload; then
  mkdir -p build
  cp "$package" "build/bb-vision-$type-$build_number.ipa"
  print "Checked build $build_number: apps/vision/build/bb-vision-$type-$build_number.ipa"
  exit 0
fi
key=(--apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID")
[[ -z "${ASC_KEY_PATH:-}" ]] || key+=(--p8-file-path "$ASC_KEY_PATH")
xcrun altool --upload-app --type "$type" --file "$package" "${key[@]}"
print "Uploaded build $build_number for $platform to App Store Connect."
