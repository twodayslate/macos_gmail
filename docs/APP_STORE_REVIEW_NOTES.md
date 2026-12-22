# Distribution and App Review notes

This is a draft for the developer to adapt before submission. It is not a claim of App Store eligibility.

The developer's current direction is direct distribution. The `GmailDesktopDirect` scheme requests the private `com.apple.private.can-load-any-content-blocker` entitlement for Safari-extension native messaging. The current team cannot provision that capability, so this scheme has not produced a runnable native-host release. The standard scheme omits that entitlement. The discussion below remains relevant only if App Store submission is reconsidered.

## Private API disclosure

Gmail Desktop uses the private WebKit `WKPreferences` property `_axCustomColorModeEnabled`, through `_setAXCustomColorModeEnabled:`, for Safari’s Adaptive Dark page rendering on macOS 27.3. The call is implemented in `GmailDesktop/Support/AdaptiveAppearance.m`, guarded with `respondsToSelector:`, and applies only when Adaptive Dark is selected. No cookie extraction, authentication bypass, or password interception is performed.

Apple’s [App Review guideline 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements) requires public APIs. Review notes do not provide an exception. A submission containing this private selector may be rejected. A public-API-only build is available with this build setting:

```sh
xcodebuild -project GmailDesktop.xcodeproj -scheme GmailDesktop \
  -configuration Release ENABLE_PRIVATE_ADAPTIVE_DARK_MODE=0 \
  -destination 'generic/platform=macOS' archive
```

The disabled variant excludes the private preference and reports its absence in Appearance settings. It does not provide Safari’s adaptive page rendering. Light, dark, and system app appearance remain available, as do Gmail’s own themes.

## Reviewer operation

- Launch normally and sign in with a Gmail account using Google’s website. No developer-operated account system or server is involved.
- Alternatively launch the executable with `--demo` to inspect a local, fictional inbox and compare adaptive versus regular rendering without authentication. Demo mode has no send operation.
- The moon toolbar button and ⇧⌘D toggle Adaptive Dark. The local demo page is light-only and shows the effect clearly.
- Settings → General → Make Default asks macOS to register the app for `mailto:`. A mail link opens a draft; it never sends automatically.
- Add Account creates a separate WebKit data store. Removing an account requires confirmation and clears its local website data.
- Notifications, launch at login, and preferred download folders require a user action. Camera/microphone access uses macOS and WebKit prompts when requested by Gmail/Meet.
- No app lock or opacity setting is included.
- Settings → Extensions can load the installed 1Password for Safari web extension using public `WKWebExtension` / `WKWebExtensionController` APIs. Required permissions are granted only after the user enables it. Its popup, background, content scripts, and native messages are managed by WebKit. The original signed `.appex` is used without copying or re-signing it; it is not part of this app's distribution. When absent, the install button opens the official Mac App Store listing. Apple/1Password installation, account, and trust prompts remain with their respective apps. Independently assess extension hosting and its installation flow for the intended distribution channel.

## Before distribution

Choose your signing team and provisioning, confirm the final bundle identifier, test Google authentication with your target account types, test downloads/uploads and notification delivery, and supply App Store privacy answers and metadata that accurately reflect Google’s embedded service. The native privacy manifest describes this app’s native code; it does not replace an assessment of Gmail’s web content. Review the app’s name and branding independently before publishing.

References: [WebKit Adaptive Dark Mode](https://webkit.org/blog/18541/introducing-adaptive-dark-mode/), [WebKit private preferences declaration](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKPreferencesPrivate.h).
