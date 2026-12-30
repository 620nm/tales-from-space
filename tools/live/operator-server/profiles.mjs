import assert from "node:assert/strict";
import { delay, withWatchdog } from "../harness.mjs";

// Follow the engine's gui-web-profile-check.mjs public profile pane. The
// browser mints and keeps the signing key. Only its public ID leaves the tab.
export async function mintProfile(deps, chrome, gatewayOrigin, waitForCanvasReady, waitForRows) {
  const tab = await deps.Cdp.tab(chrome.endpoint);
  try {
    await tab.call("Network.enable");
    await tab.navigate(gatewayOrigin + "/?join");
    await waitForCanvasReady(tab);
    const rows = await waitForRows(tab, (rows) => rows.length === 1, 15_000);
    assert.equal(rows[0]?.extractable, false, "the title must create a fresh profile");
    await tab.evaluate(`(() => {
      const canvas = document.querySelector("canvas");
      (canvas.parentElement.querySelector("textarea") ?? canvas).focus();
    })()`);
    await delay(500);
    const read = new Promise((resolve) => {
      let profileRequest;
      tab.listeners.add(({ method, params }) => {
        if (method === "Network.responseReceived" && params.response.status === 200
            && new URL(params.response.url).pathname === "/gateway/profiles/read") {
          profileRequest = params.requestId;
        }
        if (method === "Network.loadingFinished" && params.requestId === profileRequest) resolve(profileRequest);
      });
    });
    // A single-server title tabs from Join through language and profile to Public Profile.
    for (let i = 0; i < 3; ++i) await deps.tapKey(tab, deps.TAB_KEY);
    await deps.pressEnter(tab);
    const requestId = await withWatchdog("read public test profile", 12_000, () => read);
    const { body } = await tab.call("Network.getResponseBody", { requestId });
    const { profile_id } = JSON.parse(body);
    assert.match(profile_id, /^[0-9a-f]{64}$/);
    await tab.navigate("about:blank");
    return profile_id;
  } finally {
    tab.close();
  }
}

// Short notifications and terminal reasons fit a whole packet (engine
// docs/netcode/packets.md). Check the receiving browser without logging frames.
export async function receive(tab, line, trigger, terminal = false) {
  assert.ok(line, "missing message in the selected server catalog");
  let received = false, closed = false, retried = false;
  const observe = ({ method, params }) => {
    if (method === "Network.webSocketFrameReceived" && params.response.opcode === 2) {
      received ||= Buffer.from(params.response.payloadData, "base64").includes(line);
    }
    if (method === "Network.webSocketClosed") closed = true;
    if (!closed) return;
    if (method === "Network.webSocketCreated") retried = true;
    if (method === "Network.requestWillBeSent") {
      // A second attempt can stall before it opens a socket.
      const path = new URL(params.request.url).pathname;
      retried ||= path.endsWith("/assets/atlas.ron") ||
        /\/gateway\/servers\/[^/]+\/(development-)?authenticate$/.test(path);
    }
  };
  tab.listeners.add(observe);
  try {
    await trigger();
    for (const end = Date.now() + 15_000; Date.now() < end; await delay(80)) {
      if (received && (!terminal || closed)) break;
    }
    assert.ok(received, `player received no “${line}”`);
    if (terminal) {
      assert.ok(closed, "the terminal reason must close the connection");
      await delay(1500); // Past the first one-second reconnect delay.
      assert.ok(!retried, "the player retried a terminal refusal");
    }
  } finally {
    tab.listeners.delete(observe);
  }
}

export async function playerTab(deps, srv) {
  const tab = await deps.Cdp.tab(srv.player.chrome.endpoint);
  await tab.call("Network.enable");
  await tab.call("Page.addScriptToEvaluateOnNewDocument", {
    source: 'localStorage.setItem("lunatic_language", "fr")',
  });
  return {
    tab,
    join: (reason) => receive(tab, reason ?? srv.welcome, async () => {
      await tab.navigate(srv.gatewayOrigin + "/?join");
      // The owner stays connected, so joinFromTitle alone cannot prove a
      // second admission. Require the welcome or refusal on this exact tab.
      await deps.joinFromTitle(tab, srv.apiOrigin, srv.apiSecret);
    }, Boolean(reason)),
  };
}
