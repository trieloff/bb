#!/bin/zsh
# Archives DoubbleVision, checks the package and uploads it to App Store Connect,
# which offers it in TestFlight once processed. README.md has the setup.
#
#   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh [--no-upload|--archive|--finish] ios|visionos|macos
#
# iPhone and iPad get one package, with the watch app in it, Apple Vision Pro another and
# the Mac a third, which is signed with a Mac installer certificate as well.
# MAC_INSTALLER_KEYCHAIN names the keychain that has it (default: any that's in use),
# MAC_INSTALLER_PASSWORD_FILE a file with that keychain's password, if it needs one.
# The App Store Connect API key is read from
# ~/.appstoreconnect/private_keys/AuthKey_<id>.p8, or from ASC_KEY_PATH.
# BUILD_NUMBER sets the build number (default: the UTC time, so each upload is
# newer than the last). --no-upload stops after the checks and keeps the package.
#
# CI does it in two steps, --archive and then --finish. The first builds, which runs the
# plug-ins of packages, so what uploads isn't there yet (signing.sh).
set -euo pipefail

cd "${0:A:h:h}"
upload=true
step=all
case "${1:-}" in
  --no-upload) upload=false; shift ;;
  --archive) upload=false; step=archive; shift ;;
  --finish) step=finish; shift ;;
esac
type="${1:-}"
case "$type" in
  ios) platform=iOS ;;
  visionos) platform=visionOS ;;
  macos) platform="macOS,variant=Mac Catalyst" ;;
  *) print -u2 "Name the platform: Scripts/testflight.sh [--no-upload|--archive|--finish] ios|visionos|macos"; exit 1 ;;
esac
[[ -f Config/Local.xcconfig ]] || { print -u2 "Write Config/Local.xcconfig first; see README.md."; exit 1; }
if $upload; then
  : "${ASC_KEY_ID:?set ASC_KEY_ID to the App Store Connect API key that uploads}"
  : "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
fi

# Not in the system's folder for temporary files, where a package's plug-in may write.
mkdir -p build
if [[ "$step" == all ]]; then
  work="$(mktemp -d "$PWD/build/testflight-$type.XXXXXX")"
else
  work="$PWD/build/testflight-$type"
fi
if [[ "$step" == finish ]]; then
  [[ -f "$work/build-number" ]] || { print -u2 "Run it with --archive first."; exit 1; }
  build_number="$(<"$work/build-number")"
else
  [[ "$step" == all ]] || { rm -rf "$work"; mkdir "$work"; }
  build_number="${BUILD_NUMBER:-$(date -u +%y%m%d%H%M)}"
  print -r -- "$build_number" > "$work/build-number"
  xcodegen generate --quiet
fi
[[ "$step" == archive ]] || trap 'rm -rf "$work"' EXIT
# The xcodebuild on PATH may be a wrapper for simulators; an archive uses none.
xcodebuild=/usr/bin/xcodebuild

setting() { sed -nE "s/^$1 *= *(.*[^ ]) *$/\1/p" Config/Local.xcconfig | tail -1; }
bundle_id="$(setting BB_VISION_BUNDLE_ID)"
team="$(setting DEVELOPMENT_TEAM)"
[[ -n "$bundle_id" && -n "$team" ]] || {
  print -u2 "Config/Local.xcconfig needs BB_VISION_BUNDLE_ID and DEVELOPMENT_TEAM."
  exit 1
}

# What the package holds. Each target signs with a profile of its own.
parts=(
  # target, end of its identifier, setting with its profile, place in the package
  BBVision "" BB_VISION_PROFILE .
  BBVisionWidgets .widgets BB_VISION_WIDGETS_PROFILE PlugIns/BBVisionWidgets.appex
  BBVisionShare .share BB_VISION_SHARE_PROFILE PlugIns/BBVisionShare.appex
)
[[ "$type" == macos ]] && parts=(
  BBVision "" BB_VISION_MAC_PROFILE Contents
  BBVisionShare .share BB_VISION_MAC_SHARE_PROFILE Contents/PlugIns/BBVisionShare.appex/Contents
)
[[ "$type" == ios ]] && parts+=(
  BBVisionWatch .watch BB_VISION_WATCH_PROFILE Watch/BBVisionWatch.app
  BBVisionWatchWidgets .watch.widgets BB_VISION_WATCH_WIDGETS_PROFILE Watch/BBVisionWatch.app/PlugIns/BBVisionWatchWidgets.appex
)
typeset -A profiles
signing=()
for target suffix key place in "${parts[@]}"; do
  profiles[$bundle_id$suffix]="$(setting $key)"
  [[ -n "$profiles[$bundle_id$suffix]" ]] || {
    print -u2 "Config/Local.xcconfig needs $key, the App Store profile for $bundle_id$suffix."
    exit 1
  }
  signing+=("BB_PROFILE_OF_$target=$profiles[$bundle_id$suffix]")
done

if [[ "$step" != finish ]]; then
  # App Store Connect takes no framework without a version (90057), and SF Giant's has none.
  "$xcodebuild" -project BBVision.xcodeproj -scheme BBVision -derivedDataPath "$work/dd" \
    -quiet -resolvePackageDependencies
  for info in "$work"/dd/SourcePackages/artifacts/**/*.framework/{,Resources/}Info.plist(N); do
    plutil -extract CFBundleShortVersionString raw "$info" > /dev/null 2>&1 \
      || plutil -insert CFBundleShortVersionString -string 1.0 "$info"
  done
  # What's set here holds for the packages' targets too, and they know no team of their own.
  "$xcodebuild" -project BBVision.xcodeproj -scheme BBVision -configuration Release \
    -skipPackagePluginValidation \
    -destination "generic/platform=$platform" -derivedDataPath "$work/dd" \
    -archivePath "$work/BBVision.xcarchive" -quiet \
    CURRENT_PROJECT_VERSION="$build_number" CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY="Apple Distribution" $signing \
    PROVISIONING_PROFILE_SPECIFIER='$(BB_PROFILE_OF_$(TARGET_NAME))' archive
fi
[[ "$step" != archive ]] || exit 0

if [[ "$type" == macos ]]; then
  app="$(print -r -- "$work"/BBVision.xcarchive/Products/Applications/*.app(N[1]))"
  package="$work/DoubbleVision.pkg"
else
  plutil -create xml1 "$work/export.plist"
  plutil -insert method -string app-store-connect "$work/export.plist"
  plutil -insert destination -string export "$work/export.plist"
  plutil -insert teamID -string "$team" "$work/export.plist"
  plutil -insert signingStyle -string manual "$work/export.plist"
  plutil -insert signingCertificate -string "Apple Distribution" "$work/export.plist"
  plutil -insert manageAppVersionAndBuildNumber -bool false "$work/export.plist"
  /usr/libexec/PlistBuddy -c "Add :provisioningProfiles dict" "$work/export.plist"
  for id in ${(k)profiles}; do
    /usr/libexec/PlistBuddy -c "Add :provisioningProfiles:$id string $profiles[$id]" "$work/export.plist"
  done
  "$xcodebuild" -exportArchive -archivePath "$work/BBVision.xcarchive" \
    -exportOptionsPlist "$work/export.plist" -exportPath "$work/export" -quiet
  package="$(print -r -- "$work"/export/*.ipa(N[1]))"
  [[ -n "$package" ]] || { print -u2 "The export made no package."; exit 1; }

  # The package must be the one App Store Connect expects.
  unzip -q "$package" -d "$work/package"
  app="$(print -r -- "$work"/package/Payload/*.app(N[1]))"
fi
codesign --verify --deep --strict "$app"
for framework in "$app"/**/*.framework(N/); do
  info="$framework/Info.plist"
  [[ "$type" == macos ]] && info="$framework/Resources/Info.plist"
  plutil -extract CFBundleShortVersionString raw "$info" > /dev/null 2>&1 \
    || { print -u2 "$framework:t has no version."; exit 1; }
done
for target suffix key place in "${parts[@]}"; do
  part="$app/$place"
  info() { plutil -extract "$1" raw "$part/Info.plist"; }
  [[ -d "$part" ]] || { print -u2 "The package has no $target."; exit 1; }
  [[ "$(info CFBundleIdentifier)" == "$bundle_id$suffix" ]] \
    || { print -u2 "$target isn't $bundle_id$suffix."; exit 1; }
  [[ "$(info CFBundleVersion)" == "$build_number" ]] \
    || { print -u2 "$target isn't build $build_number."; exit 1; }
  signed="$part"
  [[ "$type" == macos ]] && signed="${part:h}"
  codesign -d --entitlements - --xml "$signed" > "$work/entitlements.plist" 2>/dev/null
  entitlement() { /usr/libexec/PlistBuddy -c "Print :$1" "$work/entitlements.plist" 2>/dev/null; }
  # Only packages for a device say that they're for testers.
  [[ "$type" == macos || "$(entitlement beta-reports-active)" == true ]] \
    && [[ -n "$(entitlement com.apple.developer.team-identifier)" && "$(entitlement get-task-allow)" != true ]] \
    || { print -u2 "$target isn't signed for App Store distribution."; exit 1; }
  [[ "$type" != macos || "$(entitlement com.apple.security.app-sandbox)" == true ]] \
    || { print -u2 "$target has no sandbox."; exit 1; }
done

if [[ "$type" == macos ]]; then
  keychain=()
  if [[ -n "${MAC_INSTALLER_KEYCHAIN:-}" ]]; then
    keychain=(--keychain "$MAC_INSTALLER_KEYCHAIN")
    # Through stdin, so that the password never shows among the processes.
    [[ -z "${MAC_INSTALLER_PASSWORD_FILE:-}" ]] || print -r -- \
      "unlock-keychain -p \"$(<"$MAC_INSTALLER_PASSWORD_FILE")\" \"$MAC_INSTALLER_KEYCHAIN\"" \
      | security -i > /dev/null
  fi
  productbuild --component "$app" /Applications \
    --sign "3rd Party Mac Developer Installer" "${keychain[@]}" "$package" > /dev/null
  pkgutil --check-signature "$package" > /dev/null
fi

if ! $upload; then
  cp "$package" "build/bb-vision-$type-$build_number.$package:t:e"
  print "Checked build $build_number: apps/vision/build/bb-vision-$type-$build_number.$package:t:e"
  exit 0
fi
key=(--apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID")
[[ -z "${ASC_KEY_PATH:-}" ]] || key+=(--p8-file-path "$ASC_KEY_PATH")
xcrun altool --upload-app --type "$type" --file "$package" "${key[@]}"
print "Uploaded build $build_number for $platform to App Store Connect."
