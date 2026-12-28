#!/bin/bash
# Build from local source with the user's existing Apple Development certificate.
# No downloads, sudo, system setting changes or Garmin access.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/Garmin Mac Widget"
fail() { printf '\n%s\n' "$*" >&2; exit 1; }
if [[ "${1:-}" == "--help" ]]; then
    echo 'Run bash install.sh to install in ~/Applications. Use --build-only for a temporary local build.'
    exit 0
fi
[[ $# == 0 || ( $# == 1 && "$1" == "--build-only" ) ]] || fail 'For help use bash install.sh --help'
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
/usr/bin/xcodebuild -version >/dev/null 2>&1 || fail 'Install full Xcode from the Mac App Store and open it once. Finish first launch, then try again.'
tmp=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/garmin-widget.XXXXXXXX")
# Only public certificates are inspected. The private key stays in Keychain.
valid=$(/usr/bin/security find-identity -v -p codesigning)
printf '%s\n' "$valid" | grep -q '"Apple Development:' || fail 'No valid Apple Development signing identity. In Xcode → Settings → Accounts, select your Apple Account and team. Choose Manage Certificates → + → Apple Development.'
/usr/bin/security find-certificate -a -c 'Apple Development:' -p |
    awk -v dir="$tmp" '/BEGIN CERTIFICATE/ {path=dir "/cert-" ++n ".pem"} path {print >path} /END CERTIFICATE/ {close(path); path=""}'
chosen=""
team=""
for cert in "$tmp"/cert-*.pem; do
    [[ -f "$cert" ]] || continue
    hash=$(/usr/bin/openssl x509 -in "$cert" -noout -fingerprint -sha1 | awk -F= '{gsub(/:/,"",$2);print toupper($2)}')
    [[ -n "$hash" && "$valid" == *" $hash "* ]] || continue
    ou=$(/usr/bin/openssl x509 -in "$cert" -noout -subject -nameopt RFC2253 | tr ',' '\n' | sed -n 's/^OU=//p')
    [[ "$ou" =~ ^[A-Z0-9]{10}$ ]] || continue
    [[ -z "${TEAM_ID:-}" || "$TEAM_ID" == "$ou" ]] || continue
    if [[ -n "$team" && "$team" != "$ou" ]]; then
        fail 'Multiple teams found. Select one by running TEAM_ID=YOURTEAMID bash install.sh, or use Xcode as described in the guide.'
    fi
    team="$ou"
    chosen="$hash"
done
[[ -n "$chosen" ]] || fail 'No matching development team found. Use the Xcode instructions in README.md.'
name='Garmin Mac Widget'
id="${GARMIN_BUNDLE_ID:-local.GarminMacWidget.$team}"
[[ "$id" =~ ^[a-zA-Z0-9.-]+$ ]] || fail 'Invalid application identifier.'
destination="$HOME/Applications/$name.app"
if [[ -z "${1:-}" && -e "$destination" ]]; then
    [[ ! -L "$destination" && -d "$destination" ]] || fail 'The installation path is not an application folder.'
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist")" == "$id" ]] ||
        fail 'An app with another bundle identifier is already installed. No changes were made.'
    /usr/bin/codesign --verify --strict --deep "$destination" || fail 'The existing app signature could not be verified.'
    [[ "$(/usr/bin/codesign -dvv "$destination" 2>&1 | sed -n 's/^TeamIdentifier=//p')" == "$team" ]] ||
        fail 'The installed copy uses another team. No changes were made.'
    if /bin/ps -ax -o comm= | /usr/bin/awk -v app="$destination/Contents/MacOS/$name" '$0 == app { running = 1 } END { exit !running }'; then
        fail 'Quit Garmin Mac Widget from its menu bar icon and run the installer again.'
    fi
fi
echo 'Building Garmin Mac Widget on this Mac…'
/usr/bin/xcodebuild -project "$name.xcodeproj" -scheme "$name" -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$tmp/Build" \
    "DEVELOPMENT_TEAM=$team" "GARMIN_BUNDLE_ID=$id" CODE_SIGN_STYLE=Manual \
    "CODE_SIGN_IDENTITY=$chosen" build > "$tmp/build.log" 2>&1 || {
        grep -m 5 'error:' "$tmp/build.log" >&2 || true
        fail "Xcode could not build the app. See $tmp/build.log"
    }
app="$tmp/Build/Build/Products/Release/$name.app"
check_bundle() {
    local bundle="$1" expected="$2" plist="$1/Contents/Info.plist"
    /usr/bin/codesign --verify --deep --strict "$bundle"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")" == "$expected" ]] || fail 'Bundle ID mismatch.'
    [[ "$(/usr/bin/plutil -extract GarminAppGroup raw "$plist")" == "$team.$id" ]] || fail 'Invalid shared data group.'
    [[ "$(/usr/bin/codesign -dvv "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')" == "$team" ]] || fail 'Unexpected signing team.'
    /usr/bin/codesign -d --entitlements :- "$bundle" 2>/dev/null > "$tmp/entitlements.plist"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$tmp/entitlements.plist")" == "$team.$id" ]] || fail 'App Group signature mismatch.'
}
check_bundle "$app" "$id"
check_bundle "$app/Contents/PlugIns/RunWidget.appex" "$id.RunWidget"
if [[ "${1:-}" == "--build-only" ]]; then
    echo "Verified local build at $app"
    exit 0
fi
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.garmin-install.XXXXXXXX")
# Move the verified bundle instead of leaving a second WidgetKit extension in DerivedData.
mv "$app" "$stage/new.app"
check_bundle "$stage/new.app" "$id"
if [[ -e "$destination" ]]; then mv "$destination" "$stage/previous"; fi
if ! mv "$stage/new.app" "$destination"; then
    if [[ -d "$stage/previous" ]]; then mv "$stage/previous" "$destination"; fi
    fail 'Could not install the app.'
fi
if [[ -e "$stage/previous" ]]; then
    mv "$stage/previous" "$tmp/previous"
    echo "Previous copy saved temporarily at $tmp/previous"
fi
rmdir "$stage"
/usr/bin/touch "$destination"
echo "Installed. In Finder, choose Go → Home → Applications, then open $name."
