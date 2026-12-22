// WebKit omits this event. This host exposes top-frame navigation targets
// through its real tabs.onCreated metadata, including the actual opener tab.
// No synthetic navigation is generated for tabs without an opener or URL.
(() => {
    if (location.protocol !== 'webkit-extension:') return;
    const installed = new Set();
    for (const root of new Set([globalThis.chrome, globalThis.browser])) {
        const navigation = root?.webNavigation;
        if (!navigation || navigation.onCreatedNavigationTarget || installed.has(navigation)) continue;
        installed.add(navigation);
        const listeners = new Set();
        let listening = false;
        const created = tab => {
            const url = tab.pendingUrl || tab.url;
            if (!Number.isInteger(tab.openerTabId) || !url || url === 'about:blank') return;
            const details = {sourceTabId: tab.openerTabId, sourceFrameId: 0,
                tabId: tab.id, url, timeStamp: Date.now()};
            for (const listener of listeners) {
                try { listener(details); } catch (error) { console.error(error); }
            }
        };
        const event = {
            addListener(listener, filter) {
                if (typeof listener !== 'function') throw new TypeError('Expected a navigation listener');
                if (filter !== undefined) throw new Error('Navigation target URL filters are not supported by this host');
                listeners.add(listener);
                if (!listening) { root.tabs.onCreated.addListener(created); listening = true; }
            },
            removeListener(listener) {
                listeners.delete(listener);
                if (!listeners.size && listening) { root.tabs.onCreated.removeListener(created); listening = false; }
            },
            hasListener: listener => listeners.has(listener),
            hasListeners: () => listeners.size > 0
        };
        Object.defineProperty(navigation, 'onCreatedNavigationTarget', {value: event, configurable: true, enumerable: true});
        // Keep the augmented namespace alive. WebKit can recreate a native API
        // wrapper after garbage collection and discard JavaScript properties.
        Object.defineProperty(root, 'webNavigation', {value: navigation, configurable: true, enumerable: true});
    }
})();
