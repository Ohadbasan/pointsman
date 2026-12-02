// node action.mjs <port> <extension id> <url>: loads <url> in the first tab, then clicks the extension's toolbar button there.
const [port, id, url] = process.argv.slice(2);
const ver = await (await fetch(`http://localhost:${port}/json/version`)).json();
const ws = new WebSocket(ver.webSocketDebuggerUrl);
await new Promise(r => ws.onopen = r);
let n = 0; const pending = {};
ws.onmessage = m => { const d = JSON.parse(m.data); pending[d.id]?.(d); };
const call = (method, params = {}, sessionId) => new Promise(r => { const i = ++n; pending[i] = r; ws.send(JSON.stringify({ id: i, method, params, sessionId })); });
const { result } = await call("Target.getTargets", { filter: [{}] });
const page = result.targetInfos.find(t => t.type === "page" && t.url.startsWith("http"));
const tab = result.targetInfos.find(t => t.type === "tab" && t.url === page.url) ?? result.targetInfos.find(t => t.type === "tab");
const { result: { sessionId } } = await call("Target.attachToTarget", { targetId: page.targetId, flatten: true });
await call("Page.navigate", { url }, sessionId);
await new Promise(r => setTimeout(r, 2000));
console.log(JSON.stringify(await call("Extensions.triggerAction", { id, targetId: tab.targetId })));
ws.close();
