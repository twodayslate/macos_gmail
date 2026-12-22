(() => {
    if (location.hostname !== 'mail.google.com') return;
    const bridge = window.webkit.messageHandlers.desktopNotification;
    let permission = '__NOTIFICATION_PERMISSION__';
    window.addEventListener('gmailDesktopNotificationPermission', event => {
        if (['default', 'denied', 'granted'].includes(event.detail)) permission = event.detail;
    });
    bridge.postMessage({ kind: 'status' }).then(value => { permission = value; }).catch(() => {});
    class DesktopNotification extends EventTarget {
        constructor(title, options = {}) {
            super();
            this.title = String(title);
            this.body = String(options.body || '');
            this.tag = String(options.tag || crypto.randomUUID());
            this.onclick = null;
            this.onclose = null;
            if (permission === 'granted') {
                bridge.postMessage({ kind: 'show', title: this.title, body: this.body, tag: this.tag }).catch(() => {});
            }
        }
        close() { bridge.postMessage({ kind: 'close', tag: this.tag }).catch(() => {}); }
        static get permission() { return permission; }
        static get maxActions() { return 0; }
        static async requestPermission(callback) {
            try { permission = await bridge.postMessage({ kind: 'permission' }); }
            catch { permission = 'denied'; }
            if (typeof callback === 'function') callback(permission);
            return permission;
        }
    }
    Object.defineProperty(window, 'Notification', { value: DesktopNotification, configurable: true });
})();

