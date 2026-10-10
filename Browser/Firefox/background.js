const sessions = new Map();
let port;
function connect() {
  port = browser.runtime.connectNative('local.island.firefox');
  port.onDisconnect.addListener(() => { port = null; setTimeout(connect, 3000); });
  port.onMessage.addListener(async command => {
    const item = sessions.get(command.tab);
    if (!item || item.id !== command.id) return;
    try {
      if (command.action === 'open') {
        const tab = await browser.tabs.update(command.tab, {active: true});
        await browser.windows.update(tab.windowId, {focused: true});
      } else await browser.tabs.sendMessage(command.tab, command);
    } catch (_) { sessions.delete(command.tab); }
  });
}
function publish() {
  const now = Date.now();
  for (const [tab, item] of sessions) if (now - item.seen > 6000) sessions.delete(tab);
  const selected = [...sessions.values()].sort((a, b) => Number(b.playing) - Number(a.playing) || b.activated - a.activated)[0];
  try { port?.postMessage(selected || {empty: true}); } catch (_) {}
}
browser.runtime.onMessage.addListener((message, sender) => {
  if (!sender.tab || sender.tab.incognito || sender.frameId !== 0 || message.type !== 'state') return;
  if (!/^https:\/\/(www|music)\.youtube\.com\//.test(sender.url || '')) return;
  const old = sessions.get(sender.tab.id), state = message.state;
  if (!state) sessions.delete(sender.tab.id);
  else sessions.set(sender.tab.id, {...state, tab: sender.tab.id, seen: Date.now(),
    activated: !old || state.playing && !old.playing ? Date.now() : old.activated});
  publish();
});
browser.tabs.onRemoved.addListener(tab => { sessions.delete(tab); publish(); });
connect();
setInterval(publish, 1000);
