#!/bin/bash
# Maintainer tool. A release contacts Apple's timestamp and notary services.
# Community uses ad hoc signing and a dedicated shared summary directory.
# A dry run has no signing identity, shared container, network client or URL handler.
set -euo pipefail
export LC_ALL=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { printf '%s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
bash Scripts/package.sh --dry-run [output-directory]
bash Scripts/package.sh --community [output-directory]
TEAM_ID=… NOTARY_PROFILE=… bash Scripts/package.sh --release [output-directory]

Community builds are ad hoc and unnotarized. macOS may block them.
Only --release uses Developer ID and Apple notarization. Supply a developer
team and the name of a notarytool profile stored in Keychain for that mode.
Default directory: work/packages. Use an empty directory for a repeat build.
HELP
}
case ${1:-} in
    --help) usage; exit 0 ;;
    --dry-run|--community|--release) mode=$1 ;;
    *) usage >&2; exit 2 ;;
esac
[[ $# -le 2 ]] || fail 'Too many arguments.'
root=$(cd "$(dirname "$0")/.." && pwd)
name='Garmin Mac Widget'
project="$root/$name"
version=$(plutil -extract CFBundleShortVersionString raw "$project/Host/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$project/Host/Info.plist")
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ && "$build" =~ ^[0-9]+$ ]] || fail 'Invalid app version.'
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

conditions='$(inherited)'
scheme=garminmacwidget
if [[ $mode == --release ]]; then
    [[ ${TEAM_ID:-} =~ ^[A-Z0-9]{10}$ ]] || fail 'Set TEAM_ID to the distribution team identifier.'
    [[ -n ${NOTARY_PROFILE:-} ]] || fail 'Set NOTARY_PROFILE to an existing notarytool Keychain profile name.'
    identity=$(security find-identity -v -p codesigning |
        awk -v team="$TEAM_ID" '/"Developer ID Application: / && index($0, "(" team ")\"") {print $2}')
    [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] ||
        fail 'Expected exactly one valid Developer ID Application identity for TEAM_ID.'
    id='io.github.alecchoi.GarminMacWidget'
    group="$TEAM_ID.$id"
    timestamp=--timestamp
    filename="Garmin-Mac-Widget-$version.dmg"
    volume="$name"
elif [[ $mode == --community ]]; then
    identity=-
    timestamp=--timestamp=none
    id='io.github.alecchoi.GarminMacWidget.community'
    group="unsigned.$id"
    conditions=COMMUNITY
    scheme=garminmacwidget-community
    shared='/Library/Application Support/Garmin Mac Widget Shared/'
    filename="Garmin-Mac-Widget-$version-Community.dmg"
    volume="$name Community"
else
    identity=-
    id='local.GarminMacWidget.PackagingTest'
    group="unsigned.$id"
    timestamp=--timestamp=none
    filename="LOCAL-ONLY-Garmin-Mac-Widget-$version.dmg"
    volume="$name Packaging Test"
fi

out=${2:-"$root/work/packages"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
[[ ! -e "$out/$filename" && ! -e "$out/$filename.sha256" ]] || fail 'Output already exists. Choose a new output directory.'
tmp=$(mktemp -d "$out/.packaging.XXXXXXXX")
mount="$tmp/mounted"
mounted=no
detach() {
    if [[ $modern == yes ]]; then
        diskutil eject "$mount" || return 1
    else
        hdiutil detach "$mount" || return 1
    fi
    mounted=no
}
cleanup() {
    if [[ $mounted == yes ]]; then detach || return 1; fi
    # Only clean the private staging directory created by this invocation.
    rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

echo "Archiving $name $version ($build) for Apple silicon and Intel…"
xcodebuild -project "$project/$name.xcodeproj" -scheme "$name" -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$tmp/Product.xcarchive" \
    -derivedDataPath "$tmp/DerivedData" 'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$conditions" \
    CODE_SIGNING_ALLOWED=NO "GARMIN_BUNDLE_ID=$id" "GARMIN_APP_GROUP=$group" archive \
    >"$tmp/archive.log" 2>&1 || { tail -50 "$tmp/archive.log" >&2; fail 'Archive failed.'; }

mkdir "$tmp/image"
app="$tmp/image/$volume.app"
ext="$app/Contents/PlugIns/RunWidget.appex"
ditto --noextattr --norsrc "$tmp/Product.xcarchive/Products/Applications/$name.app" "$app"
ln -s /Applications "$tmp/image/Applications"
if [[ $mode != --release ]]; then
    plutil -replace CFBundleName -string "$volume" "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "$volume" "$ext/Contents/Info.plist"
fi
if [[ $mode == --dry-run ]]; then
    plutil -remove CFBundleURLTypes "$app/Contents/Info.plist"
elif [[ $mode == --community ]]; then
    # Replacing an array index with plutil can insert an additional entry.
    plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes -json "[\"$scheme\"]" "$app/Contents/Info.plist"
fi

# Sign from the inside out. Build the ad hoc entitlements from an empty list
# so changes to the development targets cannot grant additional access.
sign_bundle() {
    local bundle=$1 role=$2 ent="$tmp/$2.plist" access=read-only key
    if [[ $mode == --release ]]; then
        cp "$project/$role/Sandbox.entitlements" "$ent"
        /usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 $group" "$ent"
    else
        plutil -create xml1 "$ent"
        /usr/libexec/PlistBuddy -c 'Add :com.apple.security.app-sandbox bool true' "$ent"
        if [[ $mode == --community ]]; then
            if [[ $role == Host ]]; then
                /usr/libexec/PlistBuddy -c 'Add :com.apple.security.network.client bool true' "$ent"
                access=read-write
            fi
            key="com.apple.security.temporary-exception.files.home-relative-path.$access"
            /usr/libexec/PlistBuddy -c "Add :$key array" -c "Add :$key:0 string '$shared'" "$ent"
        fi
    fi
    plutil -convert xml1 "$ent"
    codesign --force --sign "$identity" "$timestamp" --options runtime --entitlements "$ent" "$bundle"
}
sign_bundle "$ext" Widget
sign_bundle "$app" Host

verify_bundle() {
    local bundle=$1 expected=$2 role=$3 info="$1/Contents/Info.plist" details archs arch ent="$tmp/actual.plist"
    [[ $(plutil -extract CFBundleIdentifier raw "$info") == "$expected" &&
       $(plutil -extract GarminAppGroup raw "$info") == "$group" &&
       $(plutil -extract CFBundleShortVersionString raw "$info") == "$version" &&
       $(plutil -extract CFBundleVersion raw "$info") == "$build" ]] || fail "Metadata mismatch in $expected."
    [[ $(plutil -extract CFBundleIconName raw "$info") == AppIcon &&
       $(plutil -extract CFBundleIconFile raw "$info") == AppIcon &&
       -s "$bundle/Contents/Resources/Assets.car" &&
       -s "$bundle/Contents/Resources/AppIcon.icns" ]] || fail "Missing gallery icon in $expected."
    archs=$(xcrun lipo -archs "$bundle/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$info")")
    [[ $archs == 'arm64 x86_64' || $archs == 'x86_64 arm64' ]] || fail "Missing universal slices in $expected."
    codesign --verify --strict --deep "$bundle"
    details=$(codesign -dvvv "$bundle" 2>&1)
    [[ $details == *"Runtime Version="* ]] || fail 'Hardened runtime missing.'
    for arch in arm64 x86_64; do
        codesign -d --arch "$arch" --entitlements - --xml "$bundle" >"$ent" 2>/dev/null
        plutil -convert xml1 "$ent"
        cmp -s "$tmp/$role.plist" "$ent" || fail "Unexpected entitlements for $expected ($arch)."
    done
    [[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$ent") == true ]] || fail 'Sandbox missing.'
    if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.get-task-allow' "$ent" >/dev/null 2>&1; then
        fail 'Unexpected debugging entitlement.'
    fi
    if [[ $mode == --release ]]; then
        [[ $details == *"Authority=Developer ID Application:"* && $details == *"TeamIdentifier=$TEAM_ID"* &&
           $details == *Timestamp=* ]] || fail 'Invalid distribution signature.'
        [[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$ent") == "$group" ]] ||
            fail 'Shared group not signed correctly.'
    else
        [[ $details == *Signature=adhoc* && $details != *Authority=* ]] || fail 'Unexpected signing identity in local build.'
        if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups' "$ent" >/dev/null 2>&1; then
            fail 'Unexpected local app group.'
        fi
    fi
    if [[ $mode != --dry-run && $role == Host ]]; then
        [[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.network.client' "$ent") == true ]] ||
            fail 'Missing Garmin network entitlement.'
    elif /usr/libexec/PlistBuddy -c 'Print :com.apple.security.network.client' "$ent" >/dev/null 2>&1; then
        fail 'Unexpected network entitlement.'
    fi
}
verify_app() {
    local plugin="$1/Contents/PlugIns/RunWidget.appex"
    [[ ! -e "$1/Contents/embedded.provisionprofile" && ! -e "$plugin/Contents/embedded.provisionprofile" ]] ||
        fail 'Unexpected provisioning profile.'
    verify_bundle "$1" "$id" Host
    verify_bundle "$plugin" "$id.RunWidget" Widget
    if [[ $mode != --dry-run ]]; then
        [[ $(plutil -extract CFBundleURLTypes raw "$1/Contents/Info.plist") == 1 &&
           $(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes raw "$1/Contents/Info.plist") == 1 &&
           $(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$1/Contents/Info.plist") == "$scheme" ]] ||
            fail 'Widget URL scheme mismatch.'
    fi
    [[ $(plutil -extract GarminHostBundleID raw "$plugin/Contents/Info.plist") == "$id" ]] || fail 'Host ID mismatch.'
}
verify_app "$app"

image="$tmp/$filename"
modern=no
if diskutil image create from --help >/dev/null 2>&1; then
    modern=yes
    diskutil image create from --format UDZO --volumeName "$volume" "$tmp/image" "$image"
else
    hdiutil create -srcfolder "$tmp/image" -volname "$volume" -fs HFS+ -format UDZO -nospotlight "$image"
fi
if [[ $mode == --release ]]; then
    codesign --sign "$identity" --timestamp -i "$id.dmg" "$image"
    codesign --verify --strict "$image"
    xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait \
        --output-format plist >"$tmp/notary.plist"
    echo "Notary submission $(plutil -extract id raw "$tmp/notary.plist")"
    [[ $(plutil -extract status raw "$tmp/notary.plist") == Accepted ]] || fail 'Apple did not accept this image.'
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
    spctl --assess --type open --context context:primary-signature --verbose "$image"
fi

# Check a copy taken from the actual read-only image without opening the app
# or changing an existing installation.
hdiutil verify -quiet "$image"
if [[ $modern == yes ]]; then
    diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$image"
else
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image"
fi
mounted=yes
[[ $(readlink "$mount/Applications") == /Applications ]] || fail 'Applications shortcut missing.'
copy="$tmp/Applications/$volume.app"
mkdir "$tmp/Applications"
ditto "$mount/$volume.app" "$copy"
detach
verify_app "$copy"
if [[ $mode == --release ]]; then
    # The ticket is stapled to the outer DMG. Check the app independently
    # against Apple's published ticket without requiring a second staple.
    codesign --verify --strict --check-notarization "$copy"
    spctl --assess --type execute --verbose "$copy"
elif [[ $mode == --community ]]; then
    echo 'Community build. Ad hoc signatures only. macOS may block this unnotarized app.'
else
    echo 'Local packaging check only. Do not install or distribute this test image.'
fi
(cd "$tmp" && shasum -a 256 "$filename" >"$filename.sha256")
mv "$image" "$image.sha256" "$out/"
echo "Verified image and checksum in $out/$filename"
