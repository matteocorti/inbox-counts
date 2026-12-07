# Inbox Counts

Inbox Counts is a macOS menu bar app that shows the total number of read and unread messages in Apple Mail's All Inboxes and in a separate work inbox. Its hourly chart covers the last 24 hours, 7 days, 30 days, or 90 days.

## Build and run

The app requires macOS 13 or later. On a Mac with Xcode command-line tools and Microsoft Outlook installed in Applications, run:

```sh
bash build.sh
open "build/Inbox Counts.app"
```

The build produces a locally signed universal app for Apple silicon and Intel. See [Setup.txt](Setup.txt) for setup and first-launch instructions.

## Work inbox

- **Thunderbird** reads the selected account's synced IMAP inbox count from Thunderbird's local folder cache. This lets you keep the work account out of Apple Mail. Keep Thunderbird running so it can sync. This mode requires no add-on or Microsoft Entra registration.
- **Legacy Outlook** reads the default inbox through macOS Automation.
- **Microsoft Graph** reads the signed-in Microsoft 365 or Outlook.com inbox and requires an approved app registration with delegated `Mail.ReadBasic` permission.

Open **Hourly History** from the tray icon. While Inbox Counts is running, it checks every five minutes and keeps the latest successful reading for each inbox each hour. The history file stores timestamps and counts locally.
