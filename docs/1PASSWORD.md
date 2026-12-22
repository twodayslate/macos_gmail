# Signing in with 1Password

Gmail Desktop uses the official **1Password browser extension** from Mozilla Add-ons, loaded unchanged from its ZIP with public `WKWebExtension(resourceBaseURL:)`. The direct-distribution build implements WebKit’s public native-messaging delegates and the standard browser stdio transport to the installed, vendor-signed 1Password helper. It does not load the Safari `.appex` handler.

## Set up

1. Build **GmailDesktopDirect** with your Developer ID certificate and install the signed app in **Applications**. This configuration is unsandboxed and retains Hardened Runtime. It does not request the private Safari native-host entitlement. The standard sandboxed **GmailDesktop** configuration can load the web extension but reports that desktop integration requires the direct build.
2. Open **Settings → Extensions** or the key toolbar button. Select **Download 1Password Extension**, then enable it. The app downloads the current public release from the official [Mozilla Add-ons listing](https://addons.mozilla.org/firefox/addon/1password-x-password-manager/). It checks the listing’s fixed extension ID, HTTPS source, published size and SHA-256, then checks the parsed package ID and version. No vendor JavaScript or manifest is patched, and no third-party package is bundled in the repository or app distribution.
3. Open and unlock **1Password for Mac**. In its **Settings → Browser → Add Browser**, select the installed Gmail Desktop app. This is a trust decision: the extension can receive vault information for saving and filling. Review 1Password’s prompt yourself. See [1Password’s additional-browser guide](https://support.1password.com/additional-browsers/).
4. Reopen Gmail Desktop and click its key button. Finish any extension unlock/connection steps. Reload Google’s sign-in page if a previously loaded document has no filling suggestions. Real account filling remains an acceptance check; public API support alone does not guarantee that 1Password accepts every custom browser.

**Update Extension** fetches the latest public release explicitly. A failed update preserves the running version. **Check Again** validates the locally installed package without downloading another version. The package and receipt live under the app’s Application Support directory. Safari extension settings, cookies and vault storage are never copied. The direct build may use different WebKit/preferences storage from the earlier sandboxed app; it does not silently migrate those profiles.

## Native messaging

The host implements both `webExtensionController(_:sendMessage:toApplicationWithIdentifier:for:replyHandler:)` and `webExtensionController(_:connectUsing:for:completionHandler:)`, retaining persistent ports until disconnect/unload. The only accepted native application is `com.1password.1password`.

It reads 1Password’s registered Mozilla native-host manifest, requires `type: stdio` and the actual Firefox extension ID in `allowed_extensions`, then verifies the helper’s Apple code signature, `com.1password.browser-support` identifier and AgileBits team `2BUA8C4S2C`. It starts that executable directly, with the documented manifest-path and extension-ID arguments. It never launches an arbitrary manifest-supplied shell command or identifies Gmail Desktop as Safari, Firefox or another trusted browser. 1Password retains its own browser trust checks.

Messages use UTF-8 JSON with a native-endian UInt32 byte-count header, following [Mozilla’s native-messaging specification](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging). The transport handles partial/coalesced frames, caps incoming frames at 1 MiB and outgoing frames at 4 MiB, limits concurrent connections, times out one-shot replies, and terminates owned child processes on disconnect or unload. Blocking writes use a separate queue so a helper that stops reading cannot prevent disconnect. Payloads are only serialized/framed/forwarded; message bodies and helper stderr are not logged or stored. No 1Password vault protocol or cryptography is reimplemented.

Each Gmail account retains a separate extension controller, origin and persistent extension storage. The browser-package origin differs from the previous Safari-bundle origin. Disabling unloads the extension, disconnects its native ports and closes its windows. Removing an account also erases that profile’s extension data. Optional extension permissions retain their ordinary prompts.

## WebKit compatibility

The Firefox package also expects APIs omitted by WebKit. Small host scripts run only on extension pages; the downloaded vendor files remain unchanged. Basic `notifications` operations map to macOS local notifications, with click/button/dismiss events sent back to the extension. Delivery requires the app’s existing notification setting and macOS authorization; the adapter never requests OS permission automatically. Other notification types are rejected explicitly.

`webNavigation.onCreatedNavigationTarget` is supplied for top-frame popup/link targets using actual WebKit `tabs.onCreated` IDs, opener relationships and initial URLs. It does not invent events for tabs without an opener or navigation URL. Subframe opener tracking and navigation-target URL filters are not implemented. This is a focused compatibility layer, not full Firefox API support.

Public Apple references: [resource loading](https://developer.apple.com/documentation/webkit/wkwebextension/init(resourcebaseurl:)), [controller delegates](https://developer.apple.com/documentation/webkit/wkwebextensioncontrollerdelegate), [message ports](https://developer.apple.com/documentation/webkit/wkwebextension/messageport).

## Earlier Safari handler experiment

Version 1.1 used `WKWebExtension(appExtensionBundle:)` with the installed 1Password for Safari `.appex`. Its web interface ran, but macOS PlugInKit rejected the native handler for missing `com.apple.private.can-load-any-content-blocker`. Apple’s automatic provisioning did not authorize that entitlement for this team. Removing App Sandbox with ordinary Developer ID signing did not change that rejection. The current stdio implementation replaces this route and removes the private host-entitlement request; it does not disable any signing/provisioning validation.

## Universal Autofill

Universal Autofill is a separate 1Password feature and does not depend on the embedded extension. Follow [1Password’s guide](https://support.1password.com/mac-universal-autofill/), select Google’s email/password field and use **⌘\\**, or your configured shortcut. Unlocking, matching, trust prompts and optional automatic submission are controlled by 1Password. The wrapper’s focus helper reads only DOM attributes/layout, never field values, and never submits a form or synthesizes 1Password shortcuts.

## Validation boundary

Automated tests use fictional forms and a fictional stdio echo helper. They exercise actual WebKit one-shot and persistent delegates, framing/Unicode/size limits, unavailable helpers, blocked host names, pending-reply cancellation, full-pipe shutdown, content injection, background messaging, popup HTML, profile isolation, permissions and storage persistence. Hash/source validation and rejection of an unrelated native executable are also covered. Tests never unlock or fill a real vault. Real 1Password authorization and Gmail filling require separate acceptance checks.

The official 8.12.50.20 package was also checked separately in a fresh nonpersistent profile with the real desktop helper disabled. It reached the public native-messaging delegate after the compatibility adapters were added. The signed direct app opened the real welcome/setup interface. At that check, 1Password for Mac was locked and Gmail Desktop had not been authorized as a browser; shared unlocking and actual vault filling remain unverified.
