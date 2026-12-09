# Inbox Counts

Inbox Counts is a macOS menu bar app that shows the total number of read and unread messages in Apple Mail's All Inboxes and in a separate work inbox. Apple Mail counts include read and unread messages and exclude messages marked deleted. Its hourly chart covers the last 24 hours, 7 days, 30 days, or 90 days.

## Build and run

The app requires macOS 13 or later. On a Mac with Xcode command-line tools and Microsoft Outlook installed in Applications, run:

```sh
bash build.sh
open "build/Inbox Counts.app"
```

The build generates the macOS app icon from `Scripts/make-icon.swift` and produces a locally signed universal app for Apple silicon and Intel. See [Setup.txt](Setup.txt) for setup and first-launch instructions.

## Work inbox

- **Thunderbird** reads the selected account's synced IMAP inbox count from Thunderbird's local folder cache. This lets you keep the work account out of Apple Mail. Keep Thunderbird running so it can sync. This mode requires no add-on or Microsoft Entra registration.
- **Legacy Outlook** reads the default inbox through macOS Automation.
- **Microsoft Graph** reads the signed-in Microsoft 365 or Outlook.com inbox and requires an approved app registration with delegated `Mail.ReadBasic` permission.

Click the tray icon to see **Hourly History** immediately. While Inbox Counts is running, it checks at the interval selected in **Settings…** (five minutes by default) and keeps the latest successful reading for each inbox each hour. The history file stores timestamps and counts locally.

## Menu bar graph

Click the menu bar icon or counts to open the graph directly. Choose a time
range or toggle the dotted total in the popover. **Refresh Now** is in the header;
**Inbox details** expands to show current counts, update times, and errors.
Use **More** for **Open Graph in Window…**, **Settings…**, **Work Inbox Setup…**,
**Check for Updates…**, and **Quit Inbox Counts**. Click outside the popover or
click the menu bar icon again to close it. The popover is sized and positioned
within the active display’s visible area; expanding details scrolls inside the
same viewport. Opening **Inbox details** automatically reveals both readings;
the header actions remain pinned above the scroll area.

## Refresh and updates

Open **More → Settings…** from the tray icon to choose manual refresh or an interval
of 1, 2, 5, 10, 15, 30, or 60 minutes. The selection is saved and applies
immediately. The app also refreshes at launch and, when automatic refresh is
enabled, when the Mac wakes. **Refresh Now** works at any interval.

Choose **Check for Updates…** in the tray menu or Settings to check the latest
published stable GitHub release. If a newer version is available, choose
**Install and Relaunch…** and confirm. The updater verifies the GitHub asset's
SHA-256 checksum, app identity, release version, and code signature before
replacing the running copy. Settings, Keychain credentials, and history are
stored outside the app and retained. Use a writable Applications folder;
translocated apps must be moved and reopened first. Update checks and
installation happen only when requested.

### Inbox names

In **Settings… → Inbox names**, choose a display name for the Apple Mail inbox
and the work inbox, for example **Personal** and **Work**. Names are saved and
update the popover, graph legend, color controls, and menu bar tooltip immediately.
Leave a name blank to restore its original label. Renaming keeps the existing
history, colors, and inbox connections. Matching names remain separate graph
series, including names that match the total line.

### Graph and menu bar colors

In **Settings… → Graph colors**, choose a color for Apple Mail and Outlook.
The chart lines, points, and legend update immediately. Enable **Use graph
colors for menu bar numbers** to tint each count with its inbox's graph color.
This option is off by default; the separator and unavailable counts keep the
system text color. Colors and the menu bar option are saved between launches.
Use **Reset Graph Colors** to restore indigo and teal.

### Optional total line

Enable **Show total (dotted line)** in **Hourly History**, or the matching
option in Settings, to show the combined Apple Mail and work inbox total.
The choice is saved and is off by default. The dotted line uses the system
foreground color and sums the last successful reading for each inbox in each
hour. A total is shown only when both inboxes have a reading for that hour;
the dotted line connects the available totals across missing hours.

### Sync settings across Macs

Inbox Counts automatically syncs settings on Macs using iCloud Drive with the
same Apple Account. It uses the `Inbox Counts Settings` folder in iCloud Drive.
Existing iCloud settings take precedence when a Mac joins. Manage the
preference in **Settings → iCloud settings sync**. Changes are shared while
Inbox Counts is running.

Sync covers the refresh interval, names, colors, menu bar tint, total line
toggle, chart time range, and work inbox configuration. Sign in to Microsoft
Graph on each Mac if you use it. Thunderbird must be set up on each Mac with
the same IMAP username. Inbox history stays on the Mac that recorded it.

### Publishing a release

1. Set `CFBundleShortVersionString` and increment `CFBundleVersion` in `Info.plist`.
   Use a stable numeric version such as `1.2` or `1.2.1`.
2. Run `bash Scripts/test.sh`, then `bash Scripts/package-release.sh v1.2`
   with the matching version. Packaging requires the same tools and Outlook
   installation as a normal build and produces `build/Inbox-Counts.zip`.
3. Publish a GitHub release in this repository with the matching tag (`v1.2`)
   and attach **Inbox-Counts.zip**. Mark it as the latest stable release.
   GitHub supplies the asset's SHA-256 digest used by the updater.

Source-only releases, drafts, and prereleases cannot be installed through the
updater. A release without the app asset or its checksum reports a useful error
and offers a link to the releases page. Builds currently use local ad-hoc signing,
just like the original app; packaging does not add Developer ID notarization.

### Tests

Run `bash Scripts/test.sh` on macOS. It covers numeric version ordering, release
selection and validation, refresh preference persistence, installer replacement,
and rollback after replacement or relaunch failure. Build both supported
architectures with `bash build.sh`.

### Comparing Apple Mail counts

Inbox Counts reads the unfiltered **All Inboxes** total, excluding messages
marked deleted and counting duplicate copies with the same Message-ID only once.
Messages without a Message-ID are counted individually. It does not apply Mail's current search or message-list filters.
Compare after **Refresh Now** with Mail showing All Inboxes and no active
search or filter. Historical samples retain their original values; the corrected
counting rule applies to new readings.
