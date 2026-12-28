# Garmin Mac Widget

**[Download for Mac · 1.1.4](https://github.com/alecchoi/garmin-mac-widget/releases/download/v1.1.4/Garmin-Mac-Widget-1.1.4-Community.dmg)**   ·   [Install](#install-on-your-mac)   ·   [“Not Opened” warning](#if-macos-says-not-opened)   ·   [Get your API key and connect Garmin](#connect-your-own-garmin)   ·   [Troubleshooting](#troubleshooting)

See your latest run or workout alongside your running mileage since Monday, resting heart rate, HRV and sleep score. Pick Small or Medium for your desktop or Notification Center.

Free for personal use on **macOS 14 or later** with Apple silicon or Intel. The Community download includes the app and both widgets. No Xcode, Terminal or Apple developer account needed.

![Small and Medium in Track, Paper, Graphite, Sunset and Clear, with fictional routes and readings](Docs/Styles.png)

*Sample data and illustrated streets. Your own readings depend on your Garmin device and sync history.*

## Install on your Mac

1. [Download the disk image](https://github.com/alecchoi/garmin-mac-widget/releases/download/v1.1.4/Garmin-Mac-Widget-1.1.4-Community.dmg) and open the **.dmg** in Downloads.
2. Drag **Garmin Mac Widget Community** onto the **Applications** shortcut. Wait for the copy to finish, then eject the disk image.
3. Open **Finder → Applications → Garmin Mac Widget Community**. If you see the sample, [add your widgets](#add-your-widgets). If you see **“Garmin Mac Widget Community” Not Opened**, follow the steps below.

### If macOS says “Not Opened”

**Click Done** to close the warning and keep the app in Applications. **Move to Trash** removes it.

<p>
  <img src="Docs/Not-Opened.png" width="246" alt="Garmin Mac Widget Community Not Opened alert. Done is the lower button, below Move to Trash.">
  <img src="Docs/Privacy-and-Security.svg" width="384" alt="Settings diagram showing Privacy &amp; Security, the Security section and Open Anyway for Garmin Mac Widget Community.">
</p>

The free Community build is ad hoc signed. Apple hasn’t verified the publisher or notarized the app. **Only continue if you trust the project and downloaded this copy from the [official project release](https://github.com/alecchoi/garmin-mac-widget/releases/tag/v1.1.4).** Stop if macOS reports malware, says the app will damage your Mac or says the file is damaged.

1. Open **Apple menu → System Settings** and choose **Privacy & Security** in the sidebar.
2. Scroll down to **Security**. Find the message that says **“Garmin Mac Widget Community” was blocked to protect your Mac.** Leave **Allow applications from** unchanged.

   <img src="Docs/Open-Anyway.png" width="560" alt="The Security section in System Settings. Open Anyway appears to the right of the message that Garmin Mac Widget Community was blocked.">

3. Click **Open Anyway** to the right of the Garmin message. On some macOS versions, click **Open** first. Confirm the app name again, then approve the prompt and authenticate on your Mac if asked.
4. If the app doesn’t open automatically, open it again from **Applications**. Look for the **Sample** label before connecting Garmin.

**No Open Anyway button?** It appears for about an hour after a blocked launch. Try opening the app from **Applications** again, click **Done**, then return to **Privacy & Security**. On a managed Mac, ask your administrator if approval is unavailable.

This creates an exception for this app only. Keep Gatekeeper enabled. [Apple’s safety guidance](https://support.apple.com/en-us/102445) · [Apple’s screenshot](https://cdsassets.apple.com/live/7WUAS350/images/macos/sequoia/macos-sequoia-system-settings-privacy-and-security-open-app-anyway.png) · [Steps for your macOS version](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac)

## Add your widgets

1. **Control-click a blank spot on your desktop → Edit Widgets.** For Notification Center, click the clock and scroll to **Edit Widgets**.
2. Search for **Garmin Mac Widget Community**. Add the square **Small**, the wide **Medium**, or both. Click **Done**.
3. Click a widget to open the app. **Sample** means you’re seeing example data. [Connect Garmin](#connect-your-own-garmin) to see your own workouts.

**Finished editing?** Click outside the **Edit Widget** menu or click **Done**. Some changes may only appear after the menu closes. Give macOS about 10 seconds to refresh.

## Connect your own Garmin

Sync your watch with Garmin Connect first. One connection works for both widget sizes.

### 1. Start in the Mac app

Open **Garmin Mac Widget Community**. Click **Connect Garmin** in the top right.

<img src="Docs/Connect-Garmin.png" width="580" alt="The Mac app showing the blue Connect Garmin button above the two sample widgets.">

Click **Sign in on Garmin Connect ↗**. Sign in only on Garmin’s website. The Mac app never needs your password.

<img src="Docs/Garmin-Sign-In.png" width="470" alt="The Sign in on Garmin Connect link is directly above the empty Personal API key field.">

### 2. Get your key on Garmin’s website

After sign-in, look for **Personal API Key**. If you land on the dashboard, [open the key page](https://connect.garmin.com/app/settings/personalApiToken) or choose **Profile & Account → Settings → Personal API Key**.

1. Click **Create Key**.
2. Read the terms and accept if you agree.
3. Choose when the key should expire, then click **Create**.
4. **Copy the entire key before clicking Done.** Garmin shows it only once. Never share it or include it in a screenshot.

<img src="Docs/Personal-Key-Guide.svg" width="540" alt="Illustrated guide to finding Personal API Key in Garmin Connect settings, creating a key and copying it before Done.">

### 3. Paste the key into the Mac app

1. Return to **Garmin Mac Widget Community**. Click **Personal API key** and press **⌘V** to paste.
2. If you don’t want to send your activity’s map area to Apple, uncheck **Include streets from Apple Maps**.
3. Click **Connect** in the bottom right. The app saves your key in your Mac’s Keychain after a successful sync.

<img src="Docs/Paste-Key.png" width="470" alt="Mac connection window with the Personal API key field near the top, optional Apple Maps checkbox and blue Connect button at bottom right.">

### 4. Check that it worked

Look for a green check beside **Connected** and an **Updated** time. The example below uses sample data.

<img src="Docs/Garmin-Connected.png" width="580" alt="Example of the green Connected checkmark and last update time in the Mac app.">

Give your widgets about 10 seconds to update. If you haven’t added one yet, [add it to your desktop](#add-your-widgets).

**Still seeing Sample?** If you’ve connected on this Mac before, choose **Connect Garmin → Use saved key**. [Troubleshoot the connection](#troubleshooting).

Use your own key for personal, noncommercial use. [Garmin’s setup instructions](https://support.garmin.com/en-US/?faq=HfTwLfw1Gn2A7WS1GdAMH8) · [Key expiration and replacement](https://developer.garmin.com/gc-developer-program/personal/personal-faq/)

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
3. The app preview updates right away. If the macOS **Edit Widget** menu is open, click outside it or click **Done**. Some changes may only appear once the menu closes. Allow about 10 seconds for the desktop to catch up.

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

1. Control-click a widget and choose **Edit Widget → Customize separately**.
2. Choose its settings. Click outside the menu or click **Done** to see the widget again.
3. For a live preview, click the widget normally to open the app.

**Use Mac settings** clears app edits for that configuration. Turn off **Customize separately** to follow the linked widgets. Copies of the same size with identical separate settings share app edits. Switching configurations in the macOS editor restores any edits saved for that configuration.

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
| “Not Opened” or “Apple could not verify” | Click **Done** and [check the warning and screenshots](#if-macos-says-not-opened) before proceeding. |
| Widget missing in the gallery | Start the installed app once, close and reopen Edit Widgets, then search again. Use the Mac version of the widget. |
| An older style sticks after an upgrade | Make sure the updated app is in Applications and open it. If macOS keeps the previous extension running, restart your Mac when convenient. |
| It still says Sample | [Connect Garmin with your Personal API key](#connect-your-own-garmin). If you previously connected on this Mac, try **Use saved key**. |
| I closed the key page before copying | Garmin can’t show the key again. If it’s already saved on this Mac, try **Use saved key** first. Otherwise, [review Garmin’s replacement steps](https://developer.garmin.com/gc-developer-program/personal/personal-faq/). Deleting a key stops every app that uses it from syncing. |
| No HRV, resting heart rate or sleep score | Sync your device and check that Garmin Connect has the reading. Each missing field gets one check for yesterday. Garmin device support and data availability vary. |
| Route without streets | Enable streets in Garmin settings and refresh. A GPS track and successful map download are needed. The app can reuse the last valid map only for the same activity. |
| Sign-in failed or the key expired | Make sure you pasted the full key. To replace it, open **Garmin settings**, paste the new key into **New Personal API key (optional)** and click **Connect**. If you see **Connect Garmin** instead, [follow the setup steps](#connect-your-own-garmin). |
| Server timeout or rate limit | Keep the app running. Retry later or wait for the displayed retry time. |
| Updating | Quit the app from its menu bar icon, open the latest DMG and replace the Community app in Applications. macOS may ask you to approve the new copy or its Keychain access again. |

### Already using a personal build?

Community is a separate app. It cannot import your saved key or read your personal build’s data. Keep using the [source build instructions](Garmin%20Mac%20Widget/README.md) to update your personal copy, or quit it and connect Community separately. If you switch, add the Community widgets and remove the old ones.

[Source and build instructions](Garmin%20Mac%20Widget/README.md) · [Release notes and checksum](https://github.com/alecchoi/garmin-mac-widget/releases/tag/v1.1.4)

Independent community project. Garmin and Garmin Connect are trademarks of Garmin. This project is unaffiliated with Garmin or Apple.
