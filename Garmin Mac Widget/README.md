# Building in Xcode

[Return to setup, Garmin connection and troubleshooting](../README.md)

The app and the WidgetKit extension need the same signing team and shared App Group. This source builds for macOS 14 and later. Install full Xcode with at least the macOS 15 SDK. There are no external Swift packages.

1. Open **Garmin Mac Widget.xcodeproj**. Use the blue project icon in the navigator to view the two targets.
2. Select **Garmin Mac Widget → Signing & Capabilities**. Choose your Apple Development team under **Team**. Repeat for **RunWidget**. Choose the same team in both targets and both configurations. Leave the bundle identifiers and entitlements as provided.
3. Select the **Garmin Mac Widget** scheme and **My Mac** destination. Press **Command-R**. Confirm the summary opens. Click **Refresh sample** to publish the labeled example to both widget sizes.
4. To keep a copy, stop the running app. Choose **Product → Show Build Folder in Finder**. Under **Products → Debug**, copy the complete **Garmin Mac Widget.app** into the Applications folder inside your home folder. Keep the extension inside the app.
5. Launch that copy and follow [the widget and Garmin setup instructions](../README.md#3-try-the-widgets-with-sample-data). Use the same team for future updates.

## How it works

- **Host** reads a Personal API key from this Mac’s Keychain, exchanges it with Garmin and refreshes the run list, route, resting heart rate, HRV and sleep score. It sends the map region to Apple Maps only with streets enabled. Short-lived authorization and the reusable track stay in memory. The app never logs credentials or readings.
- **Shared** defines the local summary and the SwiftUI widget faces. One summary contains the most recent run, a simplified track, optional street image, weekly totals, selected readings and their dates. Style preferences live in a separate local file. Changing appearance makes no network request.
- **Widget** reads the saved summary from the team-scoped App Group. It has no network entitlement. It marks an entry stale after six hours or at midnight and retires the old weekly total when Monday begins.
- **Signing** uses a team-prefixed [macOS App Group](https://developer.apple.com/documentation/xcode/accessing-app-group-containers). The build settings generate the group, application ID and extension ID. Unsigned compilation alone cannot validate sharing or widget registration.

## Verify a build

From this directory, run the synthetic tests in Terminal.

```sh
bash Tests/check.sh
```

The first line prints the temporary directory containing the example gallery. The suite uses mock requests, isolated preferences, a synthetic FIT route and temporary storage. It checks local token handling, partial recovery, dated fallback, weekly rollover, duplicate activities, missing and stale content, street-map retention, appearance persistence, settings combinations, disconnect errors and scheduling. It does not require a live Garmin account.

For live verification, add both sizes, inspect **Active widgets**, and try **Refresh now**. Switch the default style, pin a different style to one widget and check it survives another refresh. Leave the app running through the next scheduled update. Compare the date of the last run with **Since Monday**, especially after Sunday rolls into Monday.

## Boundaries

The local installer looks for an existing valid Apple Development certificate. It never creates a signing certificate or registers an app with Apple. A locally signed copy is for the Mac owner’s own use. A packaged application for other people would require separate [distribution signing and notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

[Garmin Personal API](https://developer.garmin.com/gc-developer-program/personal/personal-api/) · [API reference](https://developer.garmin.com/gc-developer-program/personal/swagger-docs/) · [WidgetKit](https://developer.apple.com/documentation/widgetkit/)
