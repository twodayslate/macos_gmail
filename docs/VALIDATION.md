# Validation

Validated on December 22, 2026 with macOS 27.3 (26C62) and Xcode 27.3 (27C47), using the committed GmailDesktop scheme.

| Check | Result |
| --- | --- |
| Debug build and XCTest suite | 27 tests passed, zero failures |
| Public-API-only variant (`ENABLE_PRIVATE_ADAPTIVE_DARK_MODE=0`) | 27 tests passed, zero failures; adaptive rendering test body excluded |
| Public-API-only binary inspection | Neither private preference selector present |
| Release archive, generic macOS destination | Succeeded |
| Exported local app signature | Verified with `codesign --verify --deep --strict` |
| App sandbox entitlements | Network client, user-selected read/write, scoped bookmarks, camera, microphone |
| Native UI smoke test | Compose, mailbox and search shortcuts; settings; window reopening; save-panel attachment download completed; 1Password helper opened and returned focus to Google’s email field |
| Release app launch | Google’s Gmail sign-in page loaded; default-mail setup button enabled |
| 1Password extension discovery in Release UI | Detected installed 1Password for Safari 8.12.48.25; setup displays version, enable toggle, and explicit permission scope |
| Vendor bundle validation | Apple Mac App Store signature and vendor TeamIdentifier verified; manifest parsed without starting background or native messaging |
| Fictional extension host integration | Content injection, background/runtime messages, popup HTML, tab enumeration, profile isolation, optional-permission withholding, persistent storage across reload, disabling, and unsigned-lookalike rejection passed |
| Live installed 1Password web interface | Opened the real extension's welcome page and sign-in flow; no credentials entered |
| Live 1Password desktop connection | Blocked: PlugInKit rejects the native handler without `com.apple.private.can-load-any-content-blocker`; WebKit reports native messaging unsupported |
| Direct-distribution entitlement request | Added a dedicated Xcode scheme/configuration and entitlement file; ad-hoc signing rejected, Developer ID requires a profile, and automatic provisioning rejects the private entitlement |
| Unsandboxed Developer ID experiment | Built and launched with Hardened Runtime; signed entitlements omit App Sandbox and the private host capability. The installed extension opens, but PlugInKit still rejects its native handler for the missing private entitlement; WebKit reports native messaging unsupported |

Tests cover RFC 6068 draft parsing/encoding, recipient merging, unsupported-header rejection, origin/navigation policy, filename handling, mailbox routes, settings persistence and Dock/menu-bar visibility, the private preference availability, actual adaptive snapshot brightness, the local unread-count bridge, compose/search/navigation, preferred-account routing of incoming email links, and WebKit downloads with exact byte comparison. Four additional tests cover the 1Password login helper’s origin policy, visible password-field selection, preservation of verification-code focus, and refusal to move focus on unrelated sites. The helper never submits a form.

The five automated extension tests run an original fictional extension or perform signature/manifest discovery only. They do not start the installed vendor extension's background process or native messaging. The live UI check was separate and followed the user enabling the extension. No credentials were entered by the agent and no email was sent. The native desktop connection is blocked as described above; actual vault filling remains unverified. Live authenticated Gmail, Workspace policy variations, notification delivery, camera/microphone, launch-at-login, and the OS default-mail confirmation remain manual checks. Extension loading is opt-in because it grants new page/native access. The last working local app/ZIP remain version 1.1.0; no private-entitlement release has been packaged. App Store acceptance has not been tested or implied.
