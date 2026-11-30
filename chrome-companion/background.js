const host = "com.alt_tab_for_mac.chrome_previews";
let connection;

function connect() {
  if (connection) return;
  const port = chrome.runtime.connectNative(host);
  connection = port;
  port.onDisconnect.addListener(() => {
    // Read lastError when the companion hasn't been configured yet.
    void chrome.runtime.lastError;
    connection = undefined;
  });
  port.onMessage.addListener(async request => {
    const jpeg = await capture(request).catch(() => undefined);
    if (connection === port) port.postMessage(jpeg ? { jpeg } : {});
  });
}

async function start() {
  if (!(await chrome.alarms.get("connect"))) {
    await chrome.alarms.create("connect", { periodInMinutes: 0.5 });
  }
  connect();
}

chrome.runtime.onInstalled.addListener(start);
chrome.runtime.onStartup.addListener(start);
chrome.alarms.onAlarm.addListener(alarm => {
  if (alarm.name === "connect") connect();
});
void start();

function matches(window, request) {
  const bounds = { left: request.x, top: request.y, width: request.width, height: request.height };
  return Object.entries(bounds).every(([key, value]) =>
    Number.isFinite(value) && Math.abs(window[key] - value) <= 2
  ) && window.tabs?.length === request.titles.length &&
    window.tabs.every((tab, index) =>
      tab.title === request.titles[index] && tab.active === (index === request.selected)
    );
}

async function capture(request) {
  if (!Array.isArray(request.titles) ||
      !Number.isInteger(request.target) || !Number.isInteger(request.selected) ||
      request.target === request.selected) return;
  const targetTitle = request.titles[request.target];
  if (!targetTitle || request.titles.filter(title => title === targetTitle).length !== 1) return;
  const windows = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
  const matching = windows.filter(window => matches(window, request));
  if (matching.length !== 1) return;
  const window = matching[0];
  const tab = window.tabs[request.target];
  if (!tab || tab.discarded || tab.incognito || !/^https?:\/\//.test(tab.url ?? "")) return;

  const debuggee = { tabId: tab.id };
  await chrome.debugger.attach(debuggee, "1.3");
  let timer;
  try {
    const screenshot = await Promise.race([
      chrome.debugger.sendCommand(debuggee, "Page.captureScreenshot", {
        format: "jpeg", quality: 40, fromSurface: true, captureBeyondViewport: false
      }),
      new Promise(resolve => { timer = setTimeout(resolve, 1500); })
    ]);
    if (!screenshot?.data || screenshot.data.length > 1000000) return;
    const updated = await chrome.windows.get(window.id, { populate: true });
    const updatedTab = updated.tabs?.[request.target];
    if (matches(updated, request) && updatedTab?.id === tab.id && updatedTab.url === tab.url) {
      return screenshot.data;
    }
  } finally {
    clearTimeout(timer);
    await chrome.debugger.detach(debuggee).catch(() => {});
  }
}
