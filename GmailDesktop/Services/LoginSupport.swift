import AppKit
import WebKit

/// 1Password owns the global Autofill shortcut and all credential handling.
/// This helper only restores a visible field's focus; it never reads its value.
@MainActor enum LoginSupport {
    static let setupGuide = URL(string: "https://support.1password.com/mac-universal-autofill/")!

    static func isGoogleSignIn(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme?.lowercased() == "https" && url.host?.lowercased() == "accounts.google.com" &&
            (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
    }

    @discardableResult
    static func focusSignInField(in webView: WKWebView) async -> Bool {
        guard isGoogleSignIn(webView.url) else { return false }
        let script = """
        const fields = [...document.querySelectorAll('input')].filter(field =>
            !field.disabled && !field.readOnly && field.getClientRects().length > 0);
        const isLoginField = field => field.type === 'password' || field.type === 'email' ||
            ['username', 'one-time-code', 'current-password'].includes(field.autocomplete) ||
            field.name === 'identifier' || field.id === 'identifierId';
        const active = document.activeElement;
        const field = fields.includes(active) && isLoginField(active) ? active :
            fields.find(field => field.type === 'password' && field.autocomplete !== 'new-password') ??
            fields.find(field => field.autocomplete === 'one-time-code') ??
            fields.find(field => field.type === 'email' || field.autocomplete === 'username' ||
                field.name === 'identifier' || field.id === 'identifierId');
        if (!field) return false;
        field.focus();
        return true;
        """
        return (try? await webView.callAsyncJavaScript(script, in: nil, contentWorld: .defaultClient)) as? Bool ?? false
    }
}
