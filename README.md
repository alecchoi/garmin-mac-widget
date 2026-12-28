# Garmin Mac Widget

See your last run, pace, time, street map and weekly distance on your Mac. Both **Small** and **Medium** also show resting heart rate, overnight HRV and sleep score. The widgets work on the desktop and in Notification Center.

**[Download the project ZIP](https://github.com/alecchoi/garmin-mac-widget/archive/refs/heads/main.zip)** · [Installation](#install-on-your-mac) · [Connect Garmin](#connect-your-own-garmin) · [Troubleshooting](#troubleshooting)

This is a **source download**. You need a Mac with macOS 14 or newer, full Xcode with the macOS 15 SDK or newer, and an Apple Development signing certificate. You build and sign the app on your own Mac. There is no prebuilt or notarized app in the ZIP.

![Track, Paper, Graphite and Sunset in both widget sizes, showing fictional routes and readings](Docs/Styles.png)

*All examples above use fictional data and illustrated streets. Your real routes and readings stay out of this repository.*

## Install on your Mac

### 1. Prepare Xcode once

1. Install [Xcode from the Mac App Store](https://apps.apple.com/app/xcode/id497799835). Open it and finish the first-launch prompts. You only need macOS development support.
2. Open **Xcode → Settings → Accounts**. Add your Apple Account. If you already have an Apple Development certificate, continue to **Build and install**.
3. Select your team, open **Manage Certificates**, click **+**, then choose **Apple Development**. A Personal Team may appear under your name. Team availability and signing limits depend on [your Apple account](https://developer.apple.com/help/account/basics/about-your-developer-account).

### 2. Build and install

1. [Download the ZIP](https://github.com/alecchoi/garmin-mac-widget/archive/refs/heads/main.zip). Double-click it if your browser has not already extracted it.
2. Open the extracted folder. Find **install.sh** beside this README. You can [read the script](install.sh) before running it.
3. Open **Terminal** with Spotlight. Type `bash` followed by **one space**, then drag **install.sh** from Finder into Terminal. Press **Return**.
4. Wait for **Installed**. Xcode may ask to use your development certificate. If an error appears, see [Troubleshooting](#troubleshooting).
5. In Finder, choose **Go → Home → Applications** and open **Garmin Mac Widget**. Keep the app running.

The installer builds locally, checks both signatures and confirms the app and widget use the same App Group. It needs no administrator password, Garmin key or download service. You can also [build in Xcode](Garmin%20Mac%20Widget/README.md).

### 3. Try the widgets with sample data

1. In the app click **Sample**, then **Refresh sample**. You should see the label **Sample**.
2. Control-click a blank spot on the desktop and select **Edit Widgets**. For Notification Center, click the clock in the menu bar, scroll down and choose **Edit Widgets**.
3. Search for **Garmin Mac Widget**. Add the square **Small** or wide **Medium** widget, or both. Click **Done**.
4. Click a widget to open the app. You can check the active sizes at the bottom of the app window.

## Connect your own Garmin

1. Sync your watch with Garmin Connect.
2. In Garmin Mac Widget, click **Connect Garmin → Sign in on Garmin Connect**. Sign in on [Garmin’s website](https://connect.garmin.com/app/settings/personalApiToken).
3. On the Personal API Key page choose **Create Key**, review Garmin’s terms, choose an expiry and select **Create**. Copy the key when it appears. Garmin shows it once. Keep it private.
4. Back in the Mac app, paste only the key into **Personal API key**. Choose whether to enable **Include streets from Apple Maps**. This sends the map area of your run to Apple.
5. Click **Connect**. Look for the green **Connected** label and an **Updated** time. Your existing widgets will pick up the new summary. If macOS takes a moment to redraw, leave the widgets in place.

Use only your own key for your personal, noncommercial use. The app never asks for your Garmin email or password. Read [Garmin’s Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/) for key expiry, revocation and usage limits.

## Make it yours

Choose **Default style** in the app to change both widgets. **Track** follows the Mac’s light or dark appearance. **Paper** uses warm white and serif numbers. **Graphite** uses monochrome labels and a monospaced distance. **Sunset** uses warm accents on a plum gradient.

To customize a single copy, Control-click the widget and choose **Edit Garmin Mac Widget**. Choose the style, miles or kilometers, first recovery metric and route color. Choose **Match app** to follow the default again. macOS may tint desktop widgets.

| On the widget | What it means |
| --- | --- |
| Run distance, pace and time | The most recent run, even if it took place last week |
| Since Monday | Running distance starting at local midnight on Monday. A new week starts at zero. The bars run Monday through Sunday. |
| Heart | Resting heart rate in beats per minute |
| Waveform | Last night’s average heart rate variability in milliseconds |
| Moon | Overall sleep score out of 100 |
| A weekday beside recovery | The source day when Garmin has no reading for today. On Small a shared weekday applies to all three readings. |
| Dash or Stale | A reading is unavailable or the last sync has expired. Open the app for details. |

## Refresh and privacy

- **Refresh now** syncs manually. With automatic refresh on, the app checks every 30 minutes while running and catches up when the Mac wakes. Closing its window keeps it in the menu bar. Quitting stops refresh. To start at login, use **Garmin settings → Open Garmin Mac Widget at login**.
- Your API key lives in this Mac’s Keychain. The widget reads a local summary, simplified route and optional map. It has no network access. The host contacts Garmin and, if enabled, Apple Maps. Anyone looking at your screen may see your route and health readings.
- To remove local data, use **Garmin settings → Disconnect**. Follow any retry message. To invalidate the key, delete it on Garmin Connect too. macOS may keep a cached widget image until the next redraw.
- Never post a key, route, health reading, signing certificate or unedited screenshot in an issue.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| No signing identity | Complete step 1. Make sure Xcode lists a valid Apple Development certificate and its private key is available on this Mac. |
| Multiple teams | Use the [Xcode build instructions](Garmin%20Mac%20Widget/README.md) and choose the same team for both targets. |
| Widget missing in the gallery | Start the installed app once, close and reopen Edit Widgets, then search again. Use the Mac version of the widget. |
| It still says Sample | Click **Connect Garmin**. If you already connected on this Mac, try **Use saved key**. Check the update time and active sizes. |
| No HRV, resting heart rate or sleep score | Sync your device and check that Garmin Connect has the reading. Each missing field gets one check for yesterday. Garmin device support and data availability vary. |
| Route without streets | Enable streets in Garmin settings and refresh. A GPS track and successful map download are needed. The app can reuse the last valid map only for the same run. |
| Sign-in failed | Check that the entire Personal API key is current. Paste a replacement in Garmin settings if needed. |
| Server timeout or rate limit | Keep the app running. Retry later or wait for the displayed retry time. |
| Updating | Quit the app from its menu bar icon, download the latest project and run the installer again with the same team. |

Independent community project. Garmin and Garmin Connect are trademarks of Garmin. This project is unaffiliated with Garmin or Apple.
