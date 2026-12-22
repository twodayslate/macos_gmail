# Signing in with 1Password

Gmail Desktop has a public WebKit Safari Web Extension host for **1Password for Safari**. This is separate from 1Password for Mac's Universal Autofill and is opt-in. The installed extension's web interface runs, but the native desktop connection is currently blocked by macOS's extension-host entitlement check. The automated suite uses a fictional extension and fictional forms.

## Set up the extension

1. Click the key toolbar button, or open **Settings → Extensions**.
2. If 1Password for Safari is installed, its version appears. Enable **1Password in Gmail Desktop** to grant the extension its required manifest permissions, including reading/changing pages opened here and native messaging.
3. If it is missing, choose **Install 1Password for Safari…**. Finish installation in the Mac App Store, then return to Gmail Desktop. Detection runs when the app becomes active. **Check Again** retries discovery, and **Choose Installed App…** supports a custom location or explicit sandbox access.
4. Return to Gmail and use the key button to open the actual extension popup. Complete any extension sign-in/unlock steps yourself. The extension owns its filling suggestions and credential handling. Reload Google's sign-in page if an already-open document has no suggestions.

The official [1Password browser downloads page](https://1password.com/downloads/browser-extension) distributes the Safari extension through the [Mac App Store](https://apps.apple.com/app/id1569813296). There is no vendor-supported direct Safari-extension archive to download into our app. Gmail Desktop opens that official installer rather than redistributing, modifying, or re-signing a copy. Store downloads and Apple-account prompts must be completed there. App Store updates are picked up by discovery on the next activation.

## Host behavior

The app locates the original `com.1password.safari.extension` app-extension bundle and validates its Apple code signature and signed vendor team (`2BUA8C4S2C`) before parsing it. Both Apple Mac App Store re-signing and vendor developer signing are handled. A bundle identifier alone is not accepted.

Each Gmail account has its own persistent `WKWebExtensionController`, website store, stable extension origin, and extension storage. Account sign-in and extension settings in Safari are not imported. The host reports tabs/windows and navigation changes, displays the extension action popup, handles extension-created onboarding/options pages, and forwards extension keyboard commands only in its own focused windows. Optional extension permissions use prompts. Disabling unloads the context and closes its windows; removing an account also erases that profile's extension data.

For native messaging, the host uses WebKit's normal routing to the handler in the original signed `.appex` through `WKWebExtension(appExtensionBundle:)`. It does not implement a custom 1Password vault protocol, spoof Safari, share 1Password app groups, change 1Password trust settings, or bypass code-signing checks. The installed 1Password version or its trust policy may refuse a custom host. A local ad-hoc build is not a Developer ID-signed release. See [1Password's documented additional-browser requirements](https://support.1password.com/additional-browsers/); that document covers Chrome/Firefox extensions and does not certify this WebKit host.

## Direct-distribution native-host request

The **GmailDesktopDirect** Xcode scheme uses `Configuration/DirectDistribution.xcconfig` and `GmailDesktop/DirectDistribution.entitlements`. It requests `com.apple.private.can-load-any-content-blocker`, the entitlement identified in macOS's rejection of the native Safari handler. This scheme is intended for direct distribution and requires a signing profile that authorizes that private capability. The standard **GmailDesktop** scheme keeps the existing public entitlements so local builds continue to work.

On this Mac, normal ad-hoc signing was rejected because the entitlement requires certificate signing. A Developer ID archive then required a provisioning profile. Finally, Xcode's normal automatic provisioning with the developer team returned: **“Entitlement com.apple.private.can-load-any-content-blocker not found and could not be included in profile.”** The request is present in the project, but no working native-host binary has been produced. Distribution outside the App Store alone does not authorize the entitlement. No signing/provisioning validation is disabled.

An unsandboxed experiment on December 22, 2026 used the standard Release scheme with a temporary entitlement file omitting `com.apple.security.app-sandbox` and the private host entitlement. The build succeeded with the installed Developer ID Application certificate and Hardened Runtime enabled. Inspection of the executable's signed entitlements confirmed that App Sandbox was absent. After enabling the installed extension, PlugInKit still rejected the native handler for the missing `com.apple.private.can-load-any-content-blocker` entitlement, and WebKit reported **“Native messaging is not supported.”** Removing App Sandbox does not resolve this host check. This experiment did not change the packaged app or the committed build configurations.

Live testing of the standard build showed the real 1Password welcome/sign-in page. Its desktop connection rejected `runtime.sendNativeMessage()` with **“Native messaging is not supported.”** PlugInKit reported the missing host entitlement. An already unlocked 1Password app or Safari session cannot supply the new profile through that blocked connection. The extension would need a separate sign-in unless the native-host signing requirement is resolved. The `[ContextMenu]` diagnostic is a separate background-script error and does not describe the native connection failure.

## Universal Autofill fallback

Set up the 1Password Mac app using [1Password's Universal Autofill guide](https://support.1password.com/mac-universal-autofill/). Select Google's email or password field and press **⌘\\**, or your configured shortcut. Unlock 1Password and choose your Google login. Repeat for Google's next step if necessary. Quick Access is another option; use the shortcut configured in your installed 1Password version.

The wrapper's focus helper reads only DOM attributes/layout, never field values, and never submits a form. Unlocking, matching, permission prompts, and any automatic submission are controlled by 1Password and your settings. Gmail Desktop does not synthesize global shortcuts to control 1Password.

## Validation boundary

Automated checks verify content-script injection, runtime/background messaging, popup HTML, tab enumeration, account isolation, optional-permission behavior, persistent extension storage across context reloads, disabling, and rejection of unsigned vendor lookalikes. The installed vendor bundle is signature-checked and parsed without creating a context or starting its background/native connection. No real vault is unlocked and no credentials are filled by tests. The native connection, Google's live login, and actual 1Password filling remain manual acceptance checks.
