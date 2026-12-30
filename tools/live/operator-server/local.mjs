// The real gateway serves the title and public profiles before the authority
// starts. Register only the freshly minted owner, never a development peer.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { access, mkdtemp, rm, writeFile } from "node:fs/promises";
import { rmSync } from "node:fs";
import { createServer } from "node:net";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { createLiveScratch, withWatchdog } from "../harness.mjs";
import { mintProfile } from "./profiles.mjs";

const token = () => randomBytes(32).toString("hex");
const write = (path, body) => writeFile(path, body, { mode: 0o600, flag: "wx" });
const toml = (fields) => Object.entries(fields).map(([key, value]) =>
  `${JSON.stringify(key)} = ${JSON.stringify(value)}\n`).join("");

async function configure(deps, dir, snapshot, port, owner, welcome) {
  const rows = [];
  function key(name, scopes) {
    const secret = token();
    rows.push(`${name} ${createHash("sha256").update(secret).digest("hex")} ${scopes}\n`);
    return secret;
  }
  // No API credential can remove anyone. The staff UI owns those actions.
  const keys = {
    apiSecret: key("observer", "read,ledger,settings"),
    summary: key("report", "tfs_api.summary"),
    announce: key("announcer", "tfs_api.announce"),
  };
  const config = {
    bind: `127.0.0.1:${port}`,
    content: join(deps.PACK, "content"),
    web: snapshot,
    map: join(deps.PACK, "tests/maps/cold_outpost.ron"),
    mode: "free_build",
    audit_dir: join(dir, "audit"),
    staff_owners: join(dir, "staff-owners.txt"),
    api_keys: join(dir, "api-keys.txt"),
    pack_endpoints: join(dir, "pack-endpoints.toml"),
    settings: join(dir, "settings.toml"),
  };
  const file = join(dir, "server.toml");
  await write(config.staff_owners, owner + "\n");
  await write(config.api_keys, rows.join(""));
  await write(config.pack_endpoints, "version = 1\n");
  await write(config.settings, "[values]\n" + toml({
    "lunatic/tfs:population_limit": 2,
    "lunatic/tfs:join_policy": "allowlist",
    "lunatic/tfs:allowed_profiles": [`pk_${owner}`],
    "lunatic/tfs:shift_minutes": 15,
    "lunatic/tfs:welcome_text": welcome,
  }));
  await write(file, toml(config));
  return { ...keys, file };
}

export async function withOperatorServer(deps, exercise) {
  const load = (file) => import(pathToFileURL(join(deps.ENGINE, "tools", file)));
  const { stageSnapshot, stagePackUiDirect, xtaskBinary } = await load("dev/artifacts.mjs");
  const { waitGatewayOrigin, waitServerOrigin } = await load("dev/launch.mjs");
  const { registration } = await load("dev/config.mjs");
  const { waitForCanvasReady, waitForRows } = await load("gui-web-join.mjs");
  await access(xtaskBinary(deps.ENGINE));
  await access(join(deps.PACK, "ui/bundle.json"));
  await access(join(deps.PACK, "ui/staff.json"));
  const scratch = await createLiveScratch("operator");
  // Host grants must live outside the selected mod and the served snapshot.
  const dir = await mkdtemp(join(deps.ENGINE, "target/operator-"));
  scratch.track(() => rmSync(dir, { recursive: true, force: true }));
  const children = [];
  const browsers = [];
  const reservation = createServer((socket) => socket.destroy());
  const secret = token();
  async function start(binary, args, ready) {
    const suffix = process.platform === "win32" ? ".exe" : "";
    const env = { ...process.env };
    for (const name of Object.keys(env)) if (name.startsWith("LUNATIC_")) delete env[name];
    if (binary === "lunatic-server") env.LUNATIC_GATEWAY_SECRET = secret;
    const child = spawn(join(deps.ENGINE, "target/debug", binary + suffix), args,
      { cwd: dir, env, stdio: ["ignore", "pipe", "pipe"] });
    children.push(child);
    scratch.track(() => child.kill());
    let out = "", errors = "";
    child.stdout.on("data", (chunk) => { out = (out + chunk).slice(-8192); });
    child.stderr.on("data", (chunk) => { errors = (errors + chunk).slice(-4096); });
    const launchError = new Promise((_, reject) => child.once("error", reject));
    const origin = await Promise.race([launchError, ready(() => out, children, () => errors,
      (why, detail) => { throw Error(`${binary} ${why}\n${detail}`); })]);
    assert.equal(new URL(origin).hostname, "127.0.0.1");
    return origin;
  }
  try {
    await withWatchdog("operator-server", 300_000, async () => {
      const snapshot = stageSnapshot(deps.ENGINE, deps.PACK, scratch.dir, deps.PACK_WEB,
        (pack, to) => stagePackUiDirect(deps.ENGINE, pack, to));
      await new Promise((resolve, reject) => reservation.once("error", reject).listen(0, "127.0.0.1", resolve));
      const port = reservation.address().port;
      const gateway = join(dir, "gateway.json");
      await write(gateway, JSON.stringify({
        listen: "127.0.0.1:0",
        trusted_web: join(deps.ENGINE, "target/gui-web"),
        canonical_memory: join(dir, "canonical-memory"),
        servers: [{ ...registration({ secret, upstreamPort: port, snapshot }), allow_local_development: true }],
      }));
      const gatewayOrigin = await start("lunatic-gateway", [gateway], waitGatewayOrigin);
      async function profile(tag) {
        const chrome = await deps.launchChrome({ profileDir: join(scratch.dir, tag) });
        assert.ok(chrome, "operator-server needs a headless Chrome installation");
        browsers.push(chrome);
        scratch.track(() => chrome.process.kill());
        const id = await mintProfile(deps, chrome, gatewayOrigin, waitForCanvasReady, waitForRows);
        return { chrome, id };
      }
      const owner = await profile("owner");
      const player = await profile("player");
      assert.notEqual(player.id, owner.id);
      const welcome = "Welcome " + randomBytes(8).toString("hex");
      const config = await configure(deps, dir, snapshot, port, owner.id, welcome);
      await new Promise((resolve) => reservation.close(resolve));
      const origin = await start("lunatic-server", ["--config", config.file], waitServerOrigin);
      await exercise({ ...config, gatewayOrigin, apiOrigin: origin + "/api/v0", owner, player, welcome });
    });
  } finally {
    if (reservation.listening) reservation.close();
    await Promise.allSettled(browsers.map((browser) => browser.stop()));
    await Promise.allSettled(children.map((child) => deps.stopChild(child)));
    await rm(dir, { recursive: true, force: true, maxRetries: 5 });
    await scratch.release();
  }
}
