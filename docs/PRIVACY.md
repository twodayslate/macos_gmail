# Privacy

Gmail Desktop embeds Gmail using Apple WebKit. Google handles sign-in and Gmail functionality under its own terms and privacy policy. The native app has no analytics SDK, advertising SDK, developer backend, or telemetry.

## Local data

- Each named account has a stable UUID and a separate persistent `WKWebsiteDataStore`, which stores Google cookies, cache, and website storage in the app’s profile storage. The app never copies cookies from another application.
- UserDefaults stores account names/identifiers, appearance and behavior settings, the selected/default account, whether 1Password is enabled, and optional security-scoped bookmarks for a user-selected download folder.
- A main-frame script on `https://mail.google.com` observes Inbox unread counts for the Dock/menu bar badge. A second main-frame bridge presents Gmail notification titles, bodies, and tags through UserNotifications, subject to user authorization and app settings.
- Notification contents may appear on the lock screen according to macOS notification settings. The app uses local notifications, not a developer push server.
- When 1Password is enabled, an extension-page-only adapter can show its basic local notifications using the app’s existing notification permission and setting. It never requests permission automatically. Another adapter reports actual top-frame navigation targets and opener tab IDs to the extension through public tab events. Neither adapter is installed in ordinary Gmail or Google login page JavaScript.
- Downloads are written to a location selected by the user. Upload selection uses the native file picker. Camera and microphone use requires platform permission.
- 1Password extension hosting is off until enabled in the setup UI. Enabling grants the extension's required manifest permissions, including page access and native messaging. Optional permissions use separate prompts. The original vendor code can then read/change pages and handle vault data according to 1Password's policies. The native wrapper forwards JSON native messages as opaque payloads between the extension and the signed desktop helper using public delegate APIs. It does not interpret credential fields, log payloads or stderr, store messages, or implement vault operations.
- Each Gmail profile has its own persistent extension controller, origin, and extension storage. Safari cookies, extension settings, permissions, and vault storage are not copied. The app downloads an unmodified browser-extension ZIP from the official Mozilla Add-ons listing on request, validating the listing ID, HTTPS source, published SHA-256 and package ID/version. Mozilla receives ordinary download network metadata; no Gmail or vault data is included in the request. Application Support holds the public package and a version/checksum receipt. Third-party extension code is not bundled or re-signed in the app distribution.
- The direct-distribution build is unsandboxed, with Hardened Runtime. Desktop integration runs the installed 1Password helper after checking its code signature/vendor identity and native-host allowlist. Connecting the app in 1Password’s Browser settings is a separate user trust decision that permits saving and filling vault information. The standard sandboxed build does not launch that helper.

## Removal

Settings → Accounts → Remove and Sign Out unloads the extension and clears the selected profile’s local website and extension data before discarding the account. At least one account profile remains; sign out using Google’s account menu to sign out of the last profile. Clearing Web Cache removes only cached pages and preserves sign-in. Disabling the extension stops it and closes its windows while preserving its local sign-in for later use.

## Runtime scope

Closing the main window keeps loaded accounts available to update badges and notifications. Quitting stops the app. Background delivery is not guaranteed if macOS or WebKit suspends a page. `--demo` uses fictional local content and nonpersistent web storage.

The bundled native privacy manifest declares no native tracking or developer data collection and declares the UserDefaults required-reason API for app-specific preferences (CA92.1). Assess the embedded Gmail service separately when completing distribution privacy disclosures.
