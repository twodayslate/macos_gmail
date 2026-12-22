# Gmail Desktop

A native macOS shell for Gmail, built with SwiftUI and WebKit for **macOS 27.3 / Xcode 27.3**. It includes Safari’s Adaptive Dark page rendering through an isolated private WebKit preference. Original app code and artwork; not affiliated with Google or Mail+.

## Features

- Gmail’s live interface: mail, labels, search, compose, attachments, and Gmail’s own keyboard shortcuts.
- Multiple named accounts, each with a separate persistent WebKit profile. Switch accounts from the toolbar, menu bar, or keyboard.
- Adaptive Dark, system, light, and dark appearance; page zoom; back, forward, reload, print, and find on page.
- Default mail app registration and `mailto:` drafts, including To, Cc, Bcc, subject, and body. Choose the account used for email links.
- Menu bar access, Dock visibility, total unread badge, launch at login, and native notifications while running.
- Attachment uploads, downloads with a save panel or preferred folder, progress, cancellation, and reveal in Finder.
- Gmail sign-in popups and system camera/microphone permission prompts for Gmail/Meet.
- An opt-in Safari Web Extension host for the installed, vendor-signed **1Password for Safari** extension, with its popup, content scripts, extension shortcuts, and separate storage per Gmail account. Missing-extension setup opens its official Mac App Store installer. Universal Autofill remains available; see [1Password setup and validation limits](docs/1PASSWORD.md).

App lock and window opacity controls are intentionally omitted.

## Run

1. Open `GmailDesktop.xcodeproj` in Xcode 27.3.
2. Select the **GmailDesktop** scheme and **My Mac**. Choose your signing team for distribution, or use **Sign to Run Locally** for development.
3. Run and sign in directly with Google. Existing Mail+ sessions are not imported.
4. In **Settings → General**, choose **Make Default…** to register email links. macOS confirms the change. Notifications, launch at login, and a preferred download folder are opt-in.
5. Use the **key** toolbar button or **Settings → Extensions** to enable 1Password. If it is missing, choose **Install 1Password for Safari…**, finish installation in the Mac App Store, and return to the app. Safari’s extension permissions and vault sign-in are not imported.

No packages, API keys, OAuth client secrets, or project generators are required to open the committed project. The bundle identifier is `com.twodayslate.GmailDesktop`.

The **GmailDesktopDirect** scheme additionally requests the private Safari native-host entitlement for direct distribution. It requires a provisioning profile authorizing that capability; Apple's automatic provisioning currently rejects the entitlement for the installed developer team. The real 1Password web interface runs in the standard build, but connecting it to the already-unlocked desktop app is blocked. See [native-host signing results](docs/1PASSWORD.md#direct-distribution-native-host-request).

### Command line

```sh
xcodebuild -project GmailDesktop.xcodeproj -scheme GmailDesktop \
  -destination 'platform=macOS' -derivedDataPath build CODE_SIGN_IDENTITY=- build

xcodebuild -project GmailDesktop.xcodeproj -scheme GmailDesktop \
  -destination 'platform=macOS' -derivedDataPath build CODE_SIGN_IDENTITY=- test

open 'build/Build/Products/Debug/Gmail Desktop.app' --args --demo
```

`--demo` loads a local sample inbox with no account connection, uses nonpersistent web storage, and disables default-mail registration, login items, and the installed 1Password extension. Tests also use this mode. Extension integration tests run an original fictional extension; they never unlock or fill a real vault. A separate optional discovery test verifies and parses the installed vendor bundle without running it.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| New message | ⌘N |
| Add account | ⇧⌘N |
| Search Gmail / find on page | ⌘F / ⌥⌘F |
| Back / forward | ⌘[ / ⌘] |
| Reload | ⌘R |
| Zoom in / out / actual size | ⌘+ / ⌘− / ⌘0 |
| Toggle Adaptive Dark | ⇧⌘D |
| Inbox, Starred, Important, Sent, Drafts, All Mail, Spam, Trash | ⌘1 through ⌘8 |
| Social, Promotions, Updates, Forums | ⌥⌘1 through ⌥⌘4 |
| Select account 1–9 | ⌃⌘1 through ⌃⌘9 |
| Downloads | ⇧⌘J |
| Print | ⌘P |
| Shortcut reference | ⇧⌘/ |
| 1Password Universal Autofill (handled by 1Password for Mac) | ⌘\\ |

Enable Gmail’s **Settings → See all settings → General → Keyboard shortcuts** for Gmail’s own shortcuts such as `j`, `k`, `e`, and `r`.

## Adaptive Dark and distribution

The private API is confined to `GmailDesktop/Support/AdaptiveAppearance.m`. It guards the preference’s availability at runtime. This is the WebKit renderer, not a CSS inversion filter. Websites that declare their own dark color scheme may keep their own theme. For Gmail, choose a light/default Gmail theme when evaluating adaptive darkening.

Build with `ENABLE_PRIVATE_ADAPTIVE_DARK_MODE=0` to exclude the private selector entirely; Adaptive Dark then falls back to dark app appearance. See [distribution and review notes](docs/APP_STORE_REVIEW_NOTES.md). Disclosing private API use does not make it eligible under App Store rule 2.5.1.

## Privacy and limitations

Credentials and Gmail web data stay in WebKit’s per-account storage. The native app does not inspect passwords, use a Gmail API token, run analytics, or send data to a developer server. Its own page scripts bridge only unread counts and notification title/body/tag on Gmail’s main frame. Enabling 1Password separately grants its requested extension permissions, including reading/changing pages and native messaging. Account removal, after confirmation, clears that profile’s website and extension data. See [privacy details](docs/PRIVACY.md).

Notifications and badges depend on Gmail being loaded while the app runs; quitting stops them. Unread counts track Inbox counts and can be affected by Gmail interface or language changes. The notification bridge presents local notifications; it does not implement Web Push or service worker push. Native notification clicks open the relevant account’s Inbox. Gmail’s live authentication and Workspace policies are controlled by Google; an embedded browser may be refused for some accounts. This app does not work around those restrictions.

For release signing, enable your development team, create an archive, then export with Developer ID/notarization or your chosen distribution method. The local build is ad-hoc signed, not a notarized release. Live account sign-in, attachment flows, and notification delivery need a final check with your account before distribution; no email is sent by the test suite.

See [validation results and remaining manual checks](docs/VALIDATION.md).

## Source layout

`App` owns account and window state; `Core` handles settings, routes, and `mailto:`; `Web` contains the WKWebView delegates and small bundled scripts; `Services` handles downloads and notifications; `Views` contains native windows, menus, and settings. `scripts/generate_project.py` reproduces the committed dependency-free Xcode project. Resources use Xcode’s synchronized groups, so new source and resource files are discovered automatically.
