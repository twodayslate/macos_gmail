# Privacy

Gmail Desktop embeds Gmail using Apple WebKit. Google handles sign-in and Gmail functionality under its own terms and privacy policy. The native app has no analytics SDK, advertising SDK, developer backend, or telemetry.

## Local data

- Each named account has a stable UUID and a separate persistent `WKWebsiteDataStore`, which stores Google cookies, cache, and website storage in the app’s sandbox. The app never copies cookies from another application.
- UserDefaults stores account names/identifiers, appearance and behavior settings, the selected/default account, and an optional security-scoped bookmark for a user-selected download folder.
- A main-frame script on `https://mail.google.com` observes Inbox unread counts for the Dock/menu bar badge. A second main-frame bridge presents Gmail notification titles, bodies, and tags through UserNotifications, subject to user authorization and app settings.
- Notification contents may appear on the lock screen according to macOS notification settings. The app uses local notifications, not a developer push server.
- Downloads are written to a location selected by the user. Upload selection uses the native file picker. Camera and microphone use requires platform permission.

## Removal

Settings → Accounts → Remove and Sign Out clears the selected profile’s local website data before discarding the account. At least one account profile remains; sign out using Google’s account menu to sign out of the last profile. Clearing Web Cache removes only cached pages and preserves sign-in.

## Runtime scope

Closing the main window keeps loaded accounts available to update badges and notifications. Quitting stops the app. Background delivery is not guaranteed if macOS or WebKit suspends a page. `--demo` uses fictional local content and nonpersistent web storage.

The bundled native privacy manifest declares no native tracking or developer data collection and declares the UserDefaults required-reason API for app-specific preferences (CA92.1). Assess the embedded Gmail service separately when completing distribution privacy disclosures.
