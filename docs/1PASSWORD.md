# Signing in with 1Password

Gmail Desktop uses Google’s own sign-in page inside a WKWebView. The supported 1Password workflow is **1Password for Mac → Universal Autofill**. Safari browser extensions are not loaded by this app.

1. Set up Universal Autofill in the 1Password Mac app using [1Password’s current setup guide](https://support.1password.com/mac-universal-autofill/). Permission requirements differ between macOS versions; review them in 1Password and macOS.
2. In Gmail Desktop, select Google’s email or password field and press **⌘\\**, or the shortcut you configured in 1Password.
3. Unlock 1Password and select your Google login. Repeat for Google’s second sign-in step if necessary. Quick Access (**⇧⌘Space**) is another way to find and fill the item.

The key button appears in Gmail Desktop’s toolbar on `https://accounts.google.com`. **Account → 1Password Login…** and **Help → Sign in with 1Password…** show the same instructions. Closing the helper restores the current Google form’s focus, including a focused verification-code field or Google sign-in popup. The app does not register either global 1Password shortcut.

Gmail Desktop never requests vault access, reads password fields, imports passwords, or handles 1Password’s unlock prompts. It does not synthesize keystrokes to control 1Password or submit Google’s form. Autofill, item association/approval, and any automatic submission are controlled by 1Password and the user’s settings. This is compatibility with Universal Autofill, not an embedded 1Password extension or credential API integration.

1Password also offers [native macOS AutoFill](https://support.1password.com/macos-autofill/) for supported apps and Safari. That does not guarantee inline suggestions in an arbitrary native macOS WKWebView. This app does not claim Safari-style inline password or passkey suggestions.

Validation uses local fictional HTML forms to check focus, origin restrictions, hidden/disabled fields, verification-code focus, and absence of form submission. Filling a real 1Password item remains a manual check with your own unlocked vault and configured permissions; no actual credentials are used by tests.
