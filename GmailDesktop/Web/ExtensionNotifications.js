// Public API compatibility for extension pages. Normal websites never receive
// this handler or namespace. Vendor extension files remain unchanged.
(() => {
    if (location.protocol !== 'webkit-extension:' || !globalThis.webkit?.messageHandlers?.extensionNotifications) return;
    const handler = webkit.messageHandlers.extensionNotifications;
    const events = new Map();
    const invoke = (operation, args, callback) => {
        const promise = handler.postMessage({operation, ...args});
        if (typeof callback !== 'function') return promise;
        promise.then(value => callback(value), error => {
            const runtime = globalThis.chrome?.runtime;
            const previous = runtime && Object.getOwnPropertyDescriptor(runtime, 'lastError');
            let changed = false;
            try {
                if (runtime) {
                    Object.defineProperty(runtime, 'lastError', {configurable: true, value: {message: String(error)}});
                    changed = true;
                }
            } catch {}
            try { callback(undefined); }
            finally {
                if (changed) {
                    if (previous) Object.defineProperty(runtime, 'lastError', previous);
                    else delete runtime.lastError;
                }
            }
        });
    };
    const event = name => {
        const listeners = new Set();
        events.set(name, listeners);
        return {
            addListener(listener) {
                if (typeof listener !== 'function') throw new TypeError('Expected a notification listener');
                listeners.add(listener);
                handler.postMessage({operation: 'register'}).catch(() => {});
            },
            removeListener: listener => listeners.delete(listener),
            hasListener: listener => listeners.has(listener),
            hasListeners: () => listeners.size > 0
        };
    };
    const api = {
        onClicked: event('clicked'),
        onButtonClicked: event('buttonClicked'),
        onClosed: event('closed'),
        create(id, options, callback) {
            if (typeof id === 'object') { callback = options; options = id; id = ''; }
            return invoke('create', {id, options}, callback);
        },
        update: (id, options, callback) => invoke('update', {id, options}, callback),
        clear: (id, callback) => invoke('clear', {id}, callback),
        getAll: callback => invoke('getAll', {}, callback),
        getPermissionLevel: callback => invoke('permission', {}, callback)
    };
    for (const root of new Set([globalThis.chrome, globalThis.browser])) {
        if (root && !root.notifications) Object.defineProperty(root, 'notifications', {value: api, configurable: true});
    }
    globalThis.addEventListener('gmailDesktopExtensionNotification', event => {
        const {name, args} = event.detail ?? {};
        for (const listener of events.get(name) ?? []) {
            try { listener(...args); } catch {}
        }
    });
})();
