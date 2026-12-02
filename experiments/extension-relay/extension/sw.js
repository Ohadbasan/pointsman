// Connects to the Pointsman relay on localhost; opens any URL it is sent in this profile.
// The random id is persisted in chrome.storage.local, i.e. inside this profile's folder, so the app can
// map id -> profile directory by scanning "<profile>/Local Extension Settings/<ext id>/".
const PORT = 47811;
let ws, idPromise;
// Memoized: several startup events call connect() at once, and without this each could mint its own id.
function clientId() {
  return idPromise ??= chrome.storage.local.get("id").then(async ({ id }) => {
    if (id) return id;
    const n = "pm-" + crypto.randomUUID();
    await chrome.storage.local.set({ id: n });
    return n;
  });
}
async function connect() {
  if (ws && ws.readyState <= 1) return;
  const id = await clientId();
  ws = new WebSocket(`ws://127.0.0.1:${PORT}`);
  ws.onopen = () => ws.send(JSON.stringify({ hello: id }));
  ws.onmessage = async (e) => {
    const m = JSON.parse(e.data);
    if (m.url) {
      const wins = await chrome.windows.getAll({ windowTypes: ["normal"] });
      if (wins.length) { await chrome.tabs.create({ url: m.url, windowId: wins[0].id }); await chrome.windows.update(wins[0].id, { focused: true }); }
      else await chrome.windows.create({ url: m.url, focused: true });
      ws.send(JSON.stringify({ opened: m.url, by: id }));
    }
  };
  ws.onclose = () => { ws = null; setTimeout(connect, 1000); };
}
setInterval(() => { if (ws && ws.readyState === 1) ws.send('{"ping":1}'); }, 20000); // keeps the MV3 worker alive
chrome.alarms.create("reconnect", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
