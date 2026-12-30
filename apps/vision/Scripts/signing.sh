#!/bin/bash
# Lends a GitHub Actions runner what testflight.sh signs and uploads with, from the
# secrets of the environment "testflight", and takes it back. README.md lists them.
#
#   Scripts/signing.sh install ios|visionos|macos        what the archive is signed with
#   Scripts/signing.sh install-upload ios|visionos|macos  the rest, once that's built
#   Scripts/signing.sh remove
set -euo pipefail

app="$(cd "$(dirname "$0")/.." && pwd)"
state="${RUNNER_TEMP:?only for a GitHub Actions runner}/bb-vision-signing"
keychain="$state/signing.keychain-db"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

decode() { (umask 077 && printf '%s' "${!1}" | base64 --decode > "$2"); }

import() {
  local identity="$state/identity.p12"
  decode "$1" "$identity"
  security import "$identity" -k "$keychain" -P "${!2}" -T /usr/bin/codesign -T /usr/bin/security > /dev/null
  rm -f "$identity"
}

install_profile() {
  local profile="$state/$1" plist="$state/$1.plist" kind=mobileprovision installed
  [[ "$1" == *_MAC_* ]] && kind=provisionprofile
  decode "$1" "$profile"
  security cms -D -i "$profile" > "$plist"
  installed="$profiles/$(plutil -extract UUID raw "$plist").$kind"
  cp "$profile" "$installed"
  printf '%s\n' "$installed" >> "$state/installed"
}

require() {
  local name missing=()
  for name in "$@"; do
    [[ -n "${!name:-}" ]] || missing+=("$name")
  done
  if (( ${#missing[@]} )); then
    echo "The environment testflight lacks ${missing[*]}." >&2
    exit 1
  fi
}

install() {
  local type="$1" name value password others=()
  local needed=(BB_VISION_PROFILE_BASE64 BB_VISION_WIDGETS_PROFILE_BASE64 BB_VISION_SHARE_PROFILE_BASE64)
  case "$type" in
    ios) needed+=(BB_VISION_WATCH_PROFILE_BASE64 BB_VISION_WATCH_WIDGETS_PROFILE_BASE64) ;;
    visionos) ;;
    macos)
      needed=(BB_VISION_MAC_PROFILE_BASE64 BB_VISION_MAC_SHARE_PROFILE_BASE64)
      ;;
    *) echo "Name the platform: ios, visionos or macos." >&2; exit 1 ;;
  esac
  require LOCAL_XCCONFIG DISTRIBUTION_P12_BASE64 DISTRIBUTION_P12_PASSWORD "${needed[@]}"

  # The log is public. GitHub hides the secret as a whole, not the values in it.
  while IFS= read -r value; do
    [[ -z "$value" ]] || echo "::add-mask::$value"
  done < <(printf '%s\n' "$LOCAL_XCCONFIG" | sed -nE 's/^[A-Z_]+ *= *(.*[^ ]) *$/\1/p')

  mkdir -p "$state" "$profiles"
  chmod 700 "$state"
  printf '%s\n' "$LOCAL_XCCONFIG" > "$app/Config/Local.xcconfig"
  for name in "${needed[@]}"; do install_profile "$name"; done

  security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//' > "$state/keychains"
  password="$(openssl rand -hex 24)"
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 21600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  import DISTRIBUTION_P12_BASE64 DISTRIBUTION_P12_PASSWORD
  # So that no window asks whether they may use the keys.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" > /dev/null
  while IFS= read -r name; do others+=("$name"); done < "$state/keychains"
  security list-keychains -d user -s "$keychain" "${others[@]}"
}

install_upload() {
  local type="$1"
  require ASC_KEY_P8_BASE64
  decode ASC_KEY_P8_BASE64 "$state/AuthKey.p8"
  echo "ASC_KEY_PATH=$state/AuthKey.p8" >> "$GITHUB_ENV"
  if [[ "$type" == macos ]]; then
    require MAC_INSTALLER_KEYCHAIN_BASE64 MAC_INSTALLER_KEYCHAIN_PASSWORD
    decode MAC_INSTALLER_KEYCHAIN_BASE64 "$state/installer.keychain-db"
    (umask 077 && printf '%s' "$MAC_INSTALLER_KEYCHAIN_PASSWORD" > "$state/installer-password")
    {
      echo "MAC_INSTALLER_KEYCHAIN=$state/installer.keychain-db"
      echo "MAC_INSTALLER_PASSWORD_FILE=$state/installer-password"
    } >> "$GITHUB_ENV"
  fi
}

remove() {
  local name others=()
  if [[ -f "$state/keychains" ]]; then
    while IFS= read -r name; do others+=("$name"); done < "$state/keychains"
    security list-keychains -d user -s "${others[@]}" || true
  fi
  security delete-keychain "$keychain" 2> /dev/null || true
  if [[ -f "$state/installed" ]]; then
    while IFS= read -r name; do rm -f "$name"; done < "$state/installed"
  fi
  rm -rf "$state" "$app/Config/Local.xcconfig"
}

case "${1:-}" in
  install) install "${2:-}" ;;
  install-upload) install_upload "${2:-}" ;;
  remove) remove ;;
  *) echo "usage: Scripts/signing.sh install|install-upload ios|visionos|macos | remove" >&2; exit 1 ;;
esac
