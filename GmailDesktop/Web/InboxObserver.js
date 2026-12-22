(() => {
    if (location.hostname !== 'mail.google.com' && location.protocol !== 'file:') return;
    const post = window.webkit.messageHandlers.inboxObserver.postMessage.bind(window.webkit.messageHandlers.inboxObserver);
    let previous = -1;
    let timer;
    function update() {
        const inbox = document.querySelector('a[href$="#inbox"]');
        if (!inbox) return;
        const label = inbox.getAttribute('aria-label') || inbox.textContent || '';
        const match = label.match(/[0-9][0-9,.\s\u00a0\u202f]*/);
        const count = match ? Number(match[0].replace(/\D/g, '')) : 0;
        if (!Number.isSafeInteger(count) || count === previous) return;
        previous = count;
        post({ count });
    }
    new MutationObserver(() => {
        clearTimeout(timer);
        timer = setTimeout(update, 250);
    }).observe(document.documentElement, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['aria-label'] });
    update();
})();

