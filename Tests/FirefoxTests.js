const vm = require('node:vm');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const handlers = {}, sent = [], commands = [], opened = [];
const context = {Map, Date, Number, setInterval() {}, setTimeout() {}, browser: {
  runtime: {connectNative: () => ({onDisconnect: {addListener() {}}, onMessage: {addListener(f) {handlers.command = f;}}, postMessage: x => sent.push(x)}), onMessage: {addListener(f) {handlers.state = f;}}},
  tabs: {onRemoved: {addListener(f) {handlers.remove = f;}}, sendMessage: async (...args) => commands.push(args), update: async (id) => {opened.push(id); return {windowId: 3};}},
  windows: {update: async () => {}}
}};
vm.runInNewContext(fs.readFileSync('Browser/Firefox/background.js', 'utf8'), context);
function state(tab, id, playing, extra = {}) { handlers.state({type: 'state', state: {id, playing}}, {tab: {id: tab, ...extra}, frameId: 0, url: 'https://www.youtube.com/watch?v=' + id}); }
(async () => {
  state(1, 'abcdefghijk', true);
  state(2, '12345678901', false);
  assert.equal(sent.at(-1).tab, 1);
  state(3, 'private0000', true, {incognito: true});
  assert.equal(sent.at(-1).tab, 1);
  await handlers.command({tab: 1, id: 'wrong', action: 'toggle'});
  assert.equal(commands.length, 0);
  await handlers.command({tab: 1, id: 'abcdefghijk', action: 'toggle'});
  assert.equal(commands.length, 1);
  await handlers.command({tab: 1, id: 'abcdefghijk', action: 'open'});
  assert.deepEqual(opened, [1]);
  handlers.remove(1);
  assert.equal(sent.at(-1).tab, 2);
  handlers.remove(2);
  assert.equal(sent.at(-1).empty, true);
  console.log('PASS: browser arbitration, private-window exclusion, identity guards, exact-tab opening, closed-tab cleanup');
})();
