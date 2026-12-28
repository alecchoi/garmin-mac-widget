# Garmin Mac Widget

**[Download for Mac · 1.1.4](https://github.com/alecchoi/garmin-mac-widget/releases/download/v1.1.4/Garmin-Mac-Widget-1.1.4-Community.dmg)**   ·   [Install](#install-on-your-mac)   ·   [Connect Garmin](#connect-your-own-garmin)   ·   [Troubleshooting](#troubleshooting)

See your latest run or workout alongside your running mileage since Monday, resting heart rate, HRV and sleep score. Pick Small or Medium for your desktop or Notification Center.

Free for personal use on **macOS 14 or later** with Apple silicon or Intel. The Community download includes the app and both widgets. No Xcode, Terminal or Apple developer account needed.

![Small and Medium in Track, Paper, Graphite, Sunset and Clear, with fictional routes and readings](Docs/Styles.png)

*Sample data and illustrated streets. Your own readings depend on your Garmin device and sync history.*

## Install on your Mac

1. [Download the disk image](https://github.com/alecchoi/garmin-mac-widget/releases/download/v1.1.4/Garmin-Mac-Widget-1.1.4-Community.dmg) and open the **.dmg** in Downloads.
2. Drag **Garmin Mac Widget Community** onto the **Applications** shortcut. Wait for the copy to finish, then eject the disk image.
3. Open **Finder → Applications → Garmin Mac Widget Community**. The app starts with a clearly labeled sample.

**First launch** · The free Community build is ad hoc signed. Apple hasn’t verified the publisher or notarized the app. macOS may block it. Only proceed if you trust this project and got the file from its [GitHub release](https://github.com/alecchoi/garmin-mac-widget/releases/tag/v1.1.4). Read [Apple’s guidance on the risks and one-app approval](https://support.apple.com/guide/mac-help/mh40617/mac). If you decide to allow this copy, look for the app in **System Settings → Privacy & Security** after trying to open it. **Open Anyway** applies to that app. Never disable Gatekeeper. Stop if macOS reports malware or a damaged file, or if your organization blocks installation.

## Add your widgets

1. **Control-click a blank spot on your desktop → Edit Widgets.** For Notification Center, click the clock and scroll to **Edit Widgets**.
2. Search for **Garmin Mac Widget Community**. Add the square **Small**, the wide **Medium**, or both. Click **Done**.
3. Click a widget to open the app. Use **Refresh sample** to try it before connecting. The app lists the active sizes at the bottom.

## Connect your own Garmin

1. Sync your watch with Garmin Connect.
2. In Garmin Mac Widget, click **Connect Garmin → Sign in on Garmin Connect**. Sign in on [Garmin’s website](https://connect.garmin.com/app/settings/personalApiToken).
3. On the Personal API Key page choose **Create Key**, review Garmin’s terms, choose an expiry and select **Create**. Copy the key when it appears. Garmin shows it once. Keep it private.
4. Back in the Mac app, paste only the key into **Personal API key**. Choose whether to enable **Include streets from Apple Maps**. This sends the map area of a GPS activity to Apple.
5. Click **Connect**. Look for the green check beside **Connected** and an **Updated** time. Your existing widgets will pick up the new summary. If macOS takes a moment to redraw, leave the widgets in place.

Use only your own key for your personal, noncommercial use. The app never asks for your Garmin email or password. Read [Garmin’s Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/) for key expiry, revocation and usage limits.

## Choose the activity

1. Click a widget and open **Garmin settings**.
2. Under **Show on all widgets**, choose **Latest run** (the default) or **Latest activity** to include all sports.
3. Click **Save and refresh**. Please wait 10 seconds for changes to appear on your widgets. macOS may take longer to redraw them.

The selection applies to all copies. **This week** always counts running distance from Monday, including treadmill runs. A ride, swim or strength workout never adds running miles.

- With GPS, the widget shows the activity route. Turn on **Include streets from Apple Maps** for street imagery.
- Without GPS, the widget uses the space for workout details. Treadmill runs show distance, pace and time. Rides show speed and swims use pace per 100 yards or meters. If an activity has no distance, you see duration and average workout heart rate when available. Resting heart rate stays in the bottom row.
- Before connecting Garmin, choose a sample in **Preview** and click **Refresh sample** to try it on your desktop.

![Small and Medium sample widgets for treadmill, running without GPS, cycling and strength training](Docs/Activities.png)

## Make it yours

**Click your widget normally** to open the live editor with its size selected. The controls sit below both previews.

1. Choose **Small**, **Medium** or **Both**. Clicking a preview also selects that size.
2. Hover over a style to preview the background and type together. Click once to save. Choose a distance unit, first recovery metric and route color. Set **Metric labels → Hide** for just the icons and readings. Choose **Show** to bring the captions back.
3. The app requests a desktop refresh as soon as you click. macOS can group updates and take several seconds to redraw the desktop. Hover previews are local and skip that wait. You can close the window whenever you like.

When a widget uses separate settings, **Apply to** lets you choose which copies to edit. For example, to change the route line and hide captions everywhere, select **Both → Apply to → All copies**, then choose **Route → Pink** and **Metric labels → Hide**. Each widget keeps its style, units and reading order. The color applies to the route line over the streets. Hiding captions keeps the icons and values visible.

**Mixed** means the selected widgets disagree on that setting. **Linked widgets** excludes copies you customized separately.

![Clear with metric labels shown above and hidden below, using sample data](Docs/Labels.png)

### Choose a style

- **Clear** uses a translucent tint, simple numerals and a borderless route. The sample above shows it against a blue-gray backdrop. macOS controls the final transparency. On macOS 26 or later you can also choose [System Settings → Appearance → Icon & widget style → Clear](https://support.apple.com/guide/mac-help/change-appearance-settings-mchlp1225/mac) for native glass across all icons and widgets.
- **Track** follows light and dark mode.
- **Paper** uses the Mac system font in dark green on cream and sage.
- **Graphite** uses monochrome type and monospaced distance.
- **Sunset** pairs italic numerals with an orange-to-plum gradient.

### Keep one copy independent

If you want two copies of the same size to look different, Control-click one and choose **Edit Widget → Customize separately**. Choose its settings and click **Done**. macOS places this system panel over the widget. Click that widget normally to preview and edit its configuration in the app. **Use Mac settings** clears the app’s changes to that configuration. Turn off **Customize separately** to follow the linked widgets instead. Widgets of the same size with identical separate settings share app edits. Choosing a different configuration in the macOS editor switches to that configuration’s saved edits, if any.

**Missing colors?** macOS can [dim widgets](https://support.apple.com/guide/mac-help/mchl52be5da5/mac) and [replace gradients with its own tint](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass). The typography and map shapes still vary. For full color, these optional settings affect all desktop widgets.

- On macOS 26 or later, choose **System Settings → Desktop & Dock → Dim widgets on desktop → Never**. Under **Appearance → Icon & widget style**, choose **Default**.
- On macOS 14 or 15, choose **System Settings → Desktop & Dock → Widget style → Full-color**.

| On the widget | What it means |
| --- | --- |
| Main workout | The most recent run or activity, even if it took place last week |
| This week | Running distance starting at local midnight on Monday. A new week starts at zero. The bars run Monday through Sunday. A calendar icon marks a week with no recorded mileage. |
| Heart | Resting heart rate in beats per minute |
| Waveform | Last night’s average heart rate variability in milliseconds |
| Moon | Overall sleep score out of 100 |
| A weekday beside or below recovery | The source day when Garmin has no reading for today. On Small a single weekday before the row applies to all three readings. |
| Dash or Stale | A reading is unavailable or the last sync has expired. Open the app for details. |

## Refresh and privacy

- **Refresh now** syncs manually. With automatic refresh on, the app checks every 30 minutes while running and catches up when the Mac wakes. Closing its window keeps it in the menu bar. Quitting stops refresh. To start at login, use **Garmin settings → Open Garmin Mac Widget at login**.
- Your API key lives in this Mac’s Keychain. The widget reads a local summary, simplified route and optional map. Latest activity makes one additional single-workout query across all sports instead of a past-run lookup when needed. It has no network access. The host contacts Garmin and, if enabled, Apple Maps. Anyone looking at your screen may see your route and health readings.
- Community stores its summary and optional street map in `~/Library/Application Support/Garmin Mac Widget Shared/`. The folder is private to your macOS user. Other applications with access to your files may be able to read it. The widget has read-only access. Your Garmin key is never written there.
- To remove local data, use **Garmin settings → Disconnect**. Follow any retry message. To invalidate the key, delete it on Garmin Connect too. macOS may keep a cached widget image until the next redraw.
- Never post a key, route, health reading, signing certificate or unedited screenshot in an issue.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Widget missing in the gallery | Start the installed app once, close and reopen Edit Widgets, then search again. Use the Mac version of the widget. |
| An older style sticks after an upgrade | Make sure the updated app is in Applications and open it. If macOS keeps the previous extension running, restart your Mac when convenient. |
| It still says Sample | Click **Connect Garmin**. If you already connected on this Mac, try **Use saved key**. Check the update time and active sizes. |
| No HRV, resting heart rate or sleep score | Sync your device and check that Garmin Connect has the reading. Each missing field gets one check for yesterday. Garmin device support and data availability vary. |
| Route without streets | Enable streets in Garmin settings and refresh. A GPS track and successful map download are needed. The app can reuse the last valid map only for the same activity. |
| Sign-in failed | Check that the entire Personal API key is current. Paste a replacement in Garmin settings if needed. |
| Server timeout or rate limit | Keep the app running. Retry later or wait for the displayed retry time. |
| Updating | Quit the app from its menu bar icon, open the latest DMG and replace the Community app in Applications. macOS may ask you to approve the new copy or its Keychain access again. |

### Already using a personal build?

Community is a separate app. It cannot import your saved key or read your personal build’s data. Keep using the [source build instructions](Garmin%20Mac%20Widget/README.md) to update your personal copy, or quit it and connect Community separately. If you switch, add the Community widgets and remove the old ones.

[Source and build instructions](Garmin%20Mac%20Widget/README.md) · [Release notes and checksum](https://github.com/alecchoi/garmin-mac-widget/releases/tag/v1.1.4)

Independent community project. Garmin and Garmin Connect are trademarks of Garmin. This project is unaffiliated with Garmin or Apple.
