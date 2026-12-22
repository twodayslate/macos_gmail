# Validation

Validated December 22, 2026 on macOS 27.3 (26C62), using Xcode 27.3 (27C47). Current app version: **1.2.0 (4)**.

| Check | Result |
| --- | --- |
| Standard Debug XCTest suite | 35 tests passed, zero failures |
| DirectDistribution build | Succeeded with Developer ID signing and Hardened Runtime |
| Installed and exported app signatures | `codesign --verify --deep --strict` passed |
| Direct signed entitlements | Camera and microphone only; no App Sandbox, private Safari host entitlement or debugger entitlement |
| Public native-messaging delegates | Actual WebKit one-shot and persistent port messaging passed with a fictional stdio echo helper |
| Native transport failure handling | Partial/coalesced frames, Unicode, invalid sizes, unrelated host names, early EOF, pending-reply cancellation and disconnect with a full pipe passed |
| Extension download validation | Fixed official listing ID, HTTPS source constraints, size and SHA-256 validation covered; app downloaded official 1Password 8.12.50.20 successfully |
| Extension host integration | Content injection, background messaging, popup HTML, tabs, profile isolation, optional permissions, persistent storage and unload passed |
| Notification compatibility | Extension-only namespace, listener management, disabled delivery and absence from ordinary websites passed; no OS permission requested |
| Navigation compatibility | Event IDs matched actual WebKit tab/opener IDs and the target URL |
| Official extension startup diagnostic | Fresh nonpersistent profile reached public native messaging with the real desktop helper deliberately disabled |
| Signed app UI | Google sign-in loaded; key button opened 1Password’s welcome/setup interface; optional icon requests and telemetry declined |
| Real 1Password desktop authorization and filling | Pending: desktop app was locked; browser authorization requires the user’s trust decision |

The suite also covers RFC 6068 draft parsing/encoding, recipient merging, unsupported headers, origin/navigation policy, filenames, mailbox routes, settings persistence and Dock/menu-bar visibility, adaptive preference availability and rendered brightness, unread-count messaging, compose/search/navigation, preferred-account email-link routing, exact download bytes, and safe login-field focus selection.

Automated extension tests execute original fictional fixtures and a fictional helper. They never open a real vault. The official-package diagnostic was a separate temporary check without desktop access and is not part of the committed test suite. No credentials were entered by the agent and no email was sent.

The host compatibility layer supports basic notifications and top-frame navigation-target events. Subframe navigation targets, URL filters for that event and full Firefox API parity are not implemented. Actual notification delivery, authenticated Gmail, Workspace policies, camera/microphone, launch at login, default-mail confirmation and real 1Password filling remain manual acceptance checks. App Store acceptance and notarization have not been established.

Earlier version 1.1 checks covered the public-only adaptive-mode variant, release archive/export, attachment save-panel flow and the Safari `.appex` experiment. That native route was rejected by PlugInKit for the private host entitlement, including in an unsandboxed Developer ID build. Version 1.2 replaces it with public stdio native messaging and no longer requests that entitlement; see [1Password implementation](1PASSWORD.md).
