# Building in Xcode

[Return to setup, Garmin connection and troubleshooting](../README.md)

The personal build and its WidgetKit extension need the same signing team and shared App Group. This source builds for macOS 14 and later. Use Xcode 26 or later for the layered AppIcon asset. There are no external Swift packages.

1. Open **Garmin Mac Widget.xcodeproj**. Use the blue project icon in the navigator to view the two targets.
2. Select **Garmin Mac Widget → Signing & Capabilities**. Choose your Apple Development team under **Team**. Repeat for **RunWidget**. Choose the same team in both targets and both configurations. Leave the bundle identifiers and entitlements as provided.
3. Select the **Garmin Mac Widget** scheme and **My Mac** destination. Press **Command-R**. Confirm the summary opens. Click **Refresh sample** to publish the labeled example to both widget sizes.
4. To keep a copy, stop the running app. Choose **Product → Show Build Folder in Finder**. Under **Products → Debug**, copy the complete **Garmin Mac Widget.app** into the Applications folder inside your home folder. Keep the extension inside the app.
5. Launch that copy and follow [the widget and Garmin setup instructions](../README.md#add-your-widgets), searching for **Garmin Mac Widget** in the gallery. Use the same team for future updates.

## Build the personal edition from source

The [Community download](../README.md#install-on-your-mac) is ready to copy into Applications. The steps below are for people who prefer to build a personal copy or contribute code.

### 1. Prepare Xcode once

1. Install [Xcode from the Mac App Store](https://apps.apple.com/app/xcode/id497799835). Open it and finish the first-launch prompts. You only need macOS development support.
2. Open **Xcode → Settings → Accounts**. Add your Apple Account. If you already have an Apple Development certificate, continue to **Build and install**.
3. Select your team, open **Manage Certificates**, click **+**, then choose **Apple Development**. A Personal Team may appear under your name. Team availability and signing limits depend on [your Apple account](https://developer.apple.com/help/account/basics/about-your-developer-account).

### 2. Build and install

1. [Download the ZIP](https://github.com/alecchoi/garmin-mac-widget/archive/refs/heads/main.zip). Double-click it if your browser has not already extracted it.
2. Open the extracted folder. Find **install.sh** at the top level. You can [read the script](../install.sh) before running it.
3. Open **Terminal** with Spotlight. Type `bash` followed by **one space**, then drag **install.sh** from Finder into Terminal. Press **Return**.
4. Wait for **Installed**. Xcode may ask to use your development certificate. For signing problems, see [Signing help](#signing-help).
5. In Finder, choose **Go → Home → Applications** and open **Garmin Mac Widget**. Keep the app running.

The installer builds locally, checks both signatures and confirms the app and widget use the same App Group. It needs no administrator password, Garmin key or download service. You can also [build in Xcode](#building-in-xcode).

### Signing help

- **No signing identity** — Check that Xcode lists a valid Apple Development certificate and that its private key is available on this Mac.
- **Multiple teams** — [Build in Xcode](#building-in-xcode) and choose the same team for both targets.

## How it works

- **Host** reads a Personal API key from this Mac’s Keychain, exchanges it with Garmin and refreshes the run list, route, resting heart rate, HRV and sleep score. It sends the map region to Apple Maps only with streets enabled. Short-lived authorization and the reusable track stay in memory. The app never logs credentials or readings.
- **Shared** defines the local summary and the SwiftUI widget faces. One summary contains the selected most recent run or activity, a simplified track, optional street image, weekly totals, selected readings and their dates. The personal build keeps styles in a separate local file. Changing appearance makes no network request.
- **Widget** reads the saved summary from local storage. It has no network entitlement. It marks an entry stale after six hours or at midnight and retires the old weekly total when Monday begins.
- **Personal signing** uses a team-prefixed [macOS App Group](https://developer.apple.com/documentation/xcode/accessing-app-group-containers). The build settings generate the group, application ID and extension ID. Unsigned compilation alone cannot validate sharing or widget registration.

## Verify a build

From this directory, run the synthetic tests in Terminal.

```sh
bash Tests/check.sh
bash Tests/check.sh --community
```

The first line prints the temporary directory containing the example gallery. The suite uses mock requests, isolated preferences, a synthetic FIT route and temporary storage. It checks local token handling, partial recovery, dated fallback, weekly rollover, activity selection across relaunches, transitions between outdoor and indoor sessions, duplicate activities, missing and stale content, street-map retention, appearance persistence, settings combinations, disconnect errors and scheduling. It does not require a live Garmin account.

For live verification, add both sizes, inspect **Active widgets**, and try **Refresh now**. Click a widget, change its style, hide metric labels and verify the other size keeps its settings. Select Both and edit one field. Check that a separately customized copy keeps its own settings through a refresh. Leave the app running through the next scheduled update. Compare the date of the last run with **This week**, especially after Sunday rolls into Monday.

## Package the app

From the repository root, run `bash Scripts/package.sh --community` to make a universal, ad hoc signed DMG and SHA-256 checksum in `work/packages`. Pass an empty output directory as the last argument for another build. The packaging check mounts the disk read-only, verifies the Applications shortcut, copies the application and checks both architectures, URL scheme and sandbox entitlements. This check does not certify a first launch on another Mac.

The Community app and extension use separate identifiers from personal builds. They have no App Group entitlement. Both stay sandboxed with [narrow home-relative file access](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html) for one folder. The host writes one summary including the per-size display choices. The extension has read-only access and no network entitlement. The folder requires mode 0700 and the file is created with mode 0600. The personal build instead uses a team-scoped App Group and keeps display settings separately.

Only a publisher with a Developer ID Application signing identity and an existing notarytool Keychain profile can use `TEAM_ID=YOURTEAMID NOTARY_PROFILE=PROFILE_NAME bash Scripts/package.sh --release`. This separate path requires [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), a stapled ticket and Gatekeeper checks. Keep all credentials local. The isolated `--dry-run` image disables network and summary sharing and is for packaging tests only. Never publish a dry run or development-signed personal copy.

[Garmin Personal API](https://developer.garmin.com/gc-developer-program/personal/personal-api/) · [API reference](https://developer.garmin.com/gc-developer-program/personal/swagger-docs/) · [WidgetKit](https://developer.apple.com/documentation/widgetkit/)
