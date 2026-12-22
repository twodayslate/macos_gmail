# Validation

Validated on December 22, 2026 with macOS 27.3 (26C62) and Xcode 27.3 (27C47), using the committed GmailDesktop scheme.

| Check | Result |
| --- | --- |
| Debug build and XCTest suite | 22 tests passed, zero failures |
| Public-API-only variant (`ENABLE_PRIVATE_ADAPTIVE_DARK_MODE=0`) | 22 tests passed, zero failures; adaptive rendering test body excluded |
| Public-API-only binary inspection | Neither private preference selector present |
| Release archive, generic macOS destination | Succeeded |
| Exported local app signature | Verified with `codesign --verify --deep --strict` |
| App sandbox entitlements | Network client, user-selected read/write, scoped bookmarks, camera, microphone |
| Native UI smoke test | Compose, mailbox and search shortcuts; settings; window reopening; save-panel attachment download completed; 1Password helper opened and returned focus to Google’s email field |
| Release app launch | Google’s Gmail sign-in page loaded; default-mail setup button enabled |

Tests cover RFC 6068 draft parsing/encoding, recipient merging, unsupported-header rejection, origin/navigation policy, filename handling, mailbox routes, settings persistence and Dock/menu-bar visibility, the private preference availability, actual adaptive snapshot brightness, the local unread-count bridge, compose/search/navigation, preferred-account routing of incoming email links, and WebKit downloads with exact byte comparison. Four additional tests cover the 1Password login helper’s origin policy, visible password-field selection, preservation of verification-code focus, and refusal to move focus on unrelated sites. The helper never submits a form.

No Google account credentials were entered and no email was sent. Actual 1Password vault filling and its permission setup, live authenticated Gmail, Workspace policy variations, notification delivery, camera/microphone, launch-at-login, and the OS default-mail confirmation still require testing with the developer’s account. Local builds use ad-hoc signing; distribution requires the developer’s signing identity and the relevant export/notarization process. App Store acceptance has not been tested or implied.
