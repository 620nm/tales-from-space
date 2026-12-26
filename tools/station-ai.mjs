#!/usr/bin/env node
import crypto from "node:crypto";
import { spawnSync, execFileSync } from "node:child_process";
import fs from "node:fs";
import net from "node:net";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const PACK = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const DEFAULT_ENDPOINT = "http://127.0.0.1:8084/v1";
const MAX_TURNS = 1000;

function usage() {
  return [
    "Usage: node tools/station-ai.mjs --map FILE [--port PORT] [--qwen4 [--endpoint URL] [--turns COUNT]]",
    "Runs a prebuilt local station round. The default admits ordinary human players.",
    "--map FILE       Required RON map; relative paths are resolved from the current directory.",
    "--port PORT      Numeric loopback gateway port (default 8090).",
    "--qwen4          Also run a signed Qwen4 player against a local OpenAI-compatible endpoint.",
    "--endpoint URL   Numeric loopback HTTP endpoint (default http://127.0.0.1:8084/v1).",
    "--turns COUNT    Finite Qwen4 request budget (default 200; maximum 1000).",
    "Ctrl+C stops the owned player, gateway, and server.",
  ].join("\n");
}

function parseArgs(argv) {
  const options = { port: 8090, qwen4: false, endpoint: DEFAULT_ENDPOINT, turns: 200 };
  const seen = new Set();
  for (let index = 0; index < argv.length; index += 1) {
    const flag = argv[index];
    if (flag === "--help" || flag === "-h") return { help: true };
    if (!["--map", "--port", "--qwen4", "--endpoint", "--turns"].includes(flag))
      throw Error(`Unknown argument: ${flag}`);
    if (seen.has(flag)) throw Error(`Duplicate argument: ${flag}`);
    seen.add(flag);
    if (flag === "--qwen4") {
      options.qwen4 = true;
      continue;
    }
    const value = argv[index + 1];
    if (value === undefined || value.startsWith("--"))
      throw Error(`Missing value for ${flag}`);
    index += 1;
    if (flag === "--map") options.map = value;
    else if (flag === "--port") options.port = parseInteger(value, flag, 1, 65535);
    else if (flag === "--endpoint") options.endpoint = parseEndpoint(value);
    else options.turns = parseInteger(value, flag, 1, MAX_TURNS);
  }
  if (!options.map) throw Error("Missing required --map FILE");
  if (!options.qwen4 && (seen.has("--endpoint") || seen.has("--turns")))
    throw Error("--endpoint and --turns require --qwen4");
  options.map = resolveMap(options.map);
  return options;
}

function parseInteger(value, flag, minimum, maximum) {
  if (!/^\d+$/.test(value)) throw Error(`${flag} must be an integer from ${minimum} to ${maximum}`);
  const number = Number(value);
  if (!Number.isSafeInteger(number) || number < minimum || number > maximum)
    throw Error(`${flag} must be an integer from ${minimum} to ${maximum}`);
  return number;
}

function parseEndpoint(value) {
  let endpoint;
  try {
    endpoint = new URL(value);
  } catch {
    throw Error("--endpoint must be an HTTP URL with a numeric loopback host");
  }
  const host = endpoint.hostname.replace(/^\[|\]$/g, "");
  const version = net.isIP(host);
  const loopback = version === 4
    ? host.split(".")[0] === "127"
    : version === 6 && host.toLowerCase() === "::1";
  if (
    endpoint.protocol !== "http:" ||
    !loopback ||
    endpoint.port === "0" ||
    endpoint.username ||
    endpoint.password ||
    endpoint.search ||
    endpoint.hash
  )
    throw Error("--endpoint must be an HTTP URL with a numeric loopback host and no credentials or query");
  return endpoint.toString().replace(/\/$/, "");
}

function resolveMap(value) {
  const resolved = path.resolve(value);
  let real;
  try {
    real = fs.realpathSync(resolved);
  } catch {
    throw Error(`Map does not exist: ${resolved}`);
  }
  if (path.extname(real).toLowerCase() !== ".ron" || !fs.statSync(real).isFile())
    throw Error(`--map must name an existing .ron file: ${real}`);
  return real;
}

function hasFile(file) {
  try {
    return fs.statSync(file).isFile();
  } catch {
    return false;
  }
}

function engineRoot() {
  const configured = process.env.LUNATIC_ENGINE;
  const candidates = configured
    ? [path.resolve(configured)]
    : [path.resolve(PACK, "../lunatic"), path.resolve(PACK, "../../../lunatic")];
  for (const candidate of candidates) {
    if (["artifacts.mjs", "config.mjs", "processes.mjs", "launch.mjs"].every(
      (name) => hasFile(path.join(candidate, "tools", "dev", name)),
    )) return fs.realpathSync(candidate);
  }
  if (configured) throw Error(`LUNATIC_ENGINE has no standard tools/dev helpers: ${configured}`);
  throw Error("Could not find the sibling lunatic engine; set LUNATIC_ENGINE to its checkout");
}

function privateDirectory(directory) {
  fs.mkdirSync(directory, { recursive: true, mode: 0o700 });
  fs.chmodSync(directory, 0o700);
}

function writePrivate(file, value) {
  fs.writeFileSync(file, value, { encoding: "utf8", mode: 0o600, flag: "wx" });
  fs.chmodSync(file, 0o600);
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function logChild(children, command, args, options, logPath) {
  const logFd = fs.openSync(logPath, "a", 0o600);
  let item;
  try {
    item = children.start(command, args, {
      ...options,
      stdio: ["ignore", "pipe", "pipe"],
    });
  } catch (error) {
    fs.closeSync(logFd);
    throw error;
  }
  let closed = false;
  const closeLog = () => {
    if (closed) return;
    closed = true;
    fs.closeSync(logFd);
  };
  const collect = (stream) => {
    stream.on("data", (chunk) => {
      fs.writeSync(logFd, chunk);
      item.output = (item.output + chunk.toString("utf8")).slice(-65536);
    });
  };
  collect(item.child.stdout);
  collect(item.child.stderr);
  item.child.once("close", closeLog);
  item.child.once("error", closeLog);
  return item;
}

async function waitForServer(serverOrigin, serverItem, readyMs) {
  const deadline = Date.now() + readyMs;
  while (Date.now() < deadline) {
    if (serverItem.done)
      throw Error("Server exited before reporting a ready status");
    try {
      const response = await fetch(`${serverOrigin}/api/v0/status`, {
        signal: AbortSignal.timeout(700),
        redirect: "error",
      });
      // The socket opens before the pack installs its map. A player who
      // joins during "no round yet" is disconnected before preparation.
      await response.body?.cancel();
      if (response.ok) return;
    } catch {}
    await sleep(100);
  }
  throw Error("Server did not become ready before the startup deadline");
}

function monitorServices(serverItem, gatewayItem, stop, isStopping, runDirectory) {
  return Promise.race([
    serverItem.exited.then((result) => ({ name: "server", result })),
    gatewayItem.exited.then((result) => ({ name: "gateway", result })),
  ]).then(({ name, result }) => {
    if (isStopping()) return null;
    stop("service-exit");
    const logPath = path.join(runDirectory, `${name}.log`);
    const reason = result.signal ? `signal ${result.signal}` : `exit ${result.code ?? "unknown"}`;
    return Error(`${name} exited unexpectedly (${reason}); see ${logPath}`);
  });
}

async function waitForServices(stopped, serviceFailure) {
  const outcome = await Promise.race([
    stopped.then((reason) => ({ kind: "stop", reason })),
    serviceFailure.then((error) => ({ kind: "service", error })),
  ]);
  if (outcome.kind === "service" && outcome.error) throw outcome.error;
  if (outcome.kind === "stop" && outcome.reason === "service-exit") {
    const error = await serviceFailure;
    if (error) throw error;
  }
}

function checkWeb(serverBinary, runtimeRoot) {
  const result = spawnSync(
    serverBinary,
    ["check-web", "--pkg", path.join(runtimeRoot, "target", "gui-web"), "--require-stamp"],
    { cwd: runtimeRoot, env: process.env, stdio: "ignore" },
  );
  if (result.error || result.status !== 0)
    throw Error("The prebuilt GUI bundle does not pass the server's required protocol stamp check");
}

function cleanEphemeral(runDirectory) {
  for (const name of [
    "snapshot",
    "gateway.json",
    "qwen4.json",
    "qwen4.key",
    "llm-profiles",
    "gateway-canonical-memory",
  ]) {
    fs.rmSync(path.join(runDirectory, name), { recursive: true, force: true });
  }
}

async function run(options) {
  const engine = engineRoot();
  const runtime = process.env.LUNATIC_RUNTIME
    ? path.resolve(process.env.LUNATIC_RUNTIME)
    : engine;
  const web = process.env.LUNATIC_PACK_WEB
    ? path.resolve(process.env.LUNATIC_PACK_WEB)
    : path.join(PACK, "target", "web");
  const [artifacts, config, processTools, launch] = await Promise.all([
    import(pathToFileURL(path.join(engine, "tools/dev/artifacts.mjs"))),
    import(pathToFileURL(path.join(engine, "tools/dev/config.mjs"))),
    import(pathToFileURL(path.join(engine, "tools/dev/processes.mjs"))),
    import(pathToFileURL(path.join(engine, "tools/dev/launch.mjs"))),
  ]);
  const binaries = artifacts.nativeBinaries(runtime);
  const xtask = artifacts.xtaskBinary(runtime);
  const llm = path.join(runtime, "target", "debug", `lunatic-llm${process.platform === "win32" ? ".exe" : ""}`);
  const promptPath = path.join(PACK, "tools", "station-ai.txt");
  if (options.qwen4 && !hasFile(promptPath))
    throw Error(`Missing required prompt file: ${promptPath}`);
  const prompt = options.qwen4 ? fs.readFileSync(promptPath, "utf8") : undefined;
  for (const [name, file] of [
    ["server", binaries.server],
    ["gateway", binaries.gateway],
    ["xtask", xtask],
    ...(options.qwen4 ? [["lunatic-llm", llm]] : []),
  ]) {
    if (!hasFile(file)) throw Error(`Missing prebuilt ${name}: ${file}`);
  }
  const webFiles = ["index.html", "boot.js", "gui.css", "gui.js", "gui_bg.wasm", "pack-ui-worker.js", "ui-guest.wasm", "protocol-stamp.json"];
  for (const name of webFiles) {
    const file = path.join(runtime, "target", "gui-web", name);
    if (!hasFile(file)) throw Error(`Missing required prebuilt GUI asset: ${file}`);
  }
  artifacts.checkArtifacts(runtime, [binaries.server, binaries.gateway], web);

  const runsDirectory = path.join(PACK, "target", "station-ai", "runs");
  privateDirectory(runsDirectory);
  const runName = `${new Date().toISOString().replace(/[:.]/g, "-")}-${crypto.randomBytes(6).toString("hex")}`;
  const runDirectory = path.join(runsDirectory, runName);
  privateDirectory(runDirectory);
  const auditDirectory = path.join(runDirectory, "audit");
  privateDirectory(auditDirectory);

  const services = new processTools.Children(runtime);
  let stopRequested = false;
  let stopReason;
  let resolveStop;
  const stopped = new Promise((resolve) => { resolveStop = resolve; });
  const stop = (reason) => {
    if (stopRequested) return;
    stopRequested = true;
    stopReason = reason;
    resolveStop(reason);
    void services.stop();
  };
  const onInterrupt = () => stop("interrupt");
  const onTerminate = () => stop("terminate");
  process.once("SIGINT", onInterrupt);
  process.once("SIGTERM", onTerminate);

  try {
    const gatewayUrl = `http://127.0.0.1:${options.port}`;
    const secret = crypto.randomBytes(32).toString("hex");
    const childEnv = { ...process.env };
    delete childEnv.LUNATIC_GATEWAY_SECRET;
    let profileList;
    let llmConfig;
    if (options.qwen4) {
      const keyPath = path.join(runDirectory, "qwen4.key");
      const profileId = execFileSync(
        llm,
        ["print-profile-id", "--gateway", gatewayUrl, "--key-file", keyPath],
        { cwd: runtime, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] },
      ).trim();
      if (!/^[a-zA-Z0-9_-]+$/.test(profileId)) throw Error("lunatic-llm returned an invalid profile id");
      fs.chmodSync(keyPath, 0o600);
      profileList = path.join(runDirectory, "llm-profiles");
      writePrivate(profileList, `${profileId}\n`);
      llmConfig = path.join(runDirectory, "qwen4.json");
    }

    checkWeb(binaries.server, runtime);
    const snapshot = artifacts.stageSnapshot(
      engine,
      PACK,
      runDirectory,
      web,
      (pack, destination) => artifacts.stagePackUiDirect(runtime, pack, destination),
    );
    const serverArgs = launch.serverArgs({
      upstreamPort: 0,
      snapshot,
      localSession: false,
      mode: "space_station",
      map: options.map,
      auditDir: auditDirectory,
    });
    serverArgs.push("--content", path.join(PACK, "content"));
    if (profileList) serverArgs.push("--llm-profiles", profileList);
    const serverItem = logChild(
      services,
      binaries.server,
      serverArgs,
      { cwd: runtime, env: { ...childEnv, LUNATIC_PACK: PACK, LUNATIC_GATEWAY_SECRET: secret } },
      path.join(runDirectory, "server.log"),
    );
    const serverOrigin = await launch.waitServerOrigin(
      () => serverItem.output,
      [serverItem.child],
      () => "",
    );
    await waitForServer(serverOrigin, serverItem, launch.SERVICE_READY_MS);

    const registration = config.registration({
      secret,
      upstreamPort: Number(new URL(serverOrigin).port),
      snapshot,
    });
    registration.allow_local_development = true;
    const gatewayConfig = config.localGatewayConfig({
      listen: `127.0.0.1:${options.port}`,
      trustedWeb: path.join(runtime, "target", "gui-web"),
      server: registration,
      developmentHttp: false,
      canonicalMemory: path.join(runDirectory, "gateway-canonical-memory"),
    });
    // The helper defaults to strict local_session admission; this pair uses
    // ordinary P-256 profiles with its explicit loopback HTTP upstream.
    gatewayConfig.local_session = false;
    const gatewayPath = path.join(runDirectory, "gateway.json");
    writePrivate(gatewayPath, `${JSON.stringify(gatewayConfig)}\n`);
    const gatewayItem = logChild(
      services,
      binaries.gateway,
      [gatewayPath],
      { cwd: runtime, env: childEnv },
      path.join(runDirectory, "gateway.log"),
    );
    const readyUrl = await launch.waitGatewayOrigin(
      () => gatewayItem.output,
      [serverItem.child, gatewayItem.child],
      () => "",
    );
    const serviceFailure = monitorServices(
      serverItem,
      gatewayItem,
      stop,
      () => stopRequested,
      runDirectory,
    );
    console.log(`Local station round ready: ${readyUrl}`);
    console.log(`Private run record: ${runDirectory}`);
    console.log("Ctrl+C stops the local player, gateway, and server.");

    if (options.qwen4) {
      const fieldTools = [
        "move_step", "approach", "approach_or_interact", "interact_conduit", "interact_component",
        "examine", "drop_item", "swap_hands", "set_active_hand", "use_self",
        "use_item", "use_on_other_hand",
      ];
      const modelConfig = {
        gateway_url: readyUrl,
        server_id: "local",
        profile_key_path: path.join(runDirectory, "qwen4.key"),
        language: "en",
        create_profile_key: false,
        xtask_bin: xtask,
        provider: {
          vendor: "open_ai_compatible",
          endpoint: options.endpoint,
          model: "qwen4",
          thinking_level: "off",
          temperature: 0.2,
          require_tool_call: true,
          max_request_bytes: 114688,
          timeout_ms: 125000,
          max_tokens: 1536,
        },
        limits: {
          max_requests: options.turns,
          max_input_tokens: options.turns * 75000,
          max_output_tokens: options.turns * 1536,
          max_total_tokens: options.turns * 76536,
          max_retries: 0,
        },
        // Let the one-second dashboard refresh after a hand action.
        turn_interval_ms: 1250,
        settle_ms: 300,
        wait_while_ready: true,
        standby_after_wait_ms: 15_000,
        transcript_path: path.join(runDirectory, "transcript.jsonl"),
        host_instructions: prompt,
        observation: {
          primary: { ui_root: "ai/panel", omit_action_hints: true },
          remote: { ui_root: "ai/panel" },
        },
        tool_access: {
          primary: ["ui_edit", "ui_press", "say", "wait"],
          primary_controls: [
            "preparation/name", "preparation/add", "preparation/ready",
            "ai/refresh", "ai/tab", "ai/prev", "ai/next", "ai/device", "ai/deploy", "ai/report",
          ],
          remote_controls: ["ai/recall"],
          nearby_ground_gestures: ["alt_primary"],
          pause_after_success: ["say"],
          required_ui: Object.fromEntries(fieldTools.map((tool) => [tool, "ai/pilot/repair"])),
          // The core carries the Common radio. The shell handles field work.
          remote: [...fieldTools, "ui_press", "wait"],
          pause_rejected_tools: true,
        },
      };
      writePrivate(llmConfig, `${JSON.stringify(modelConfig)}\n`);
      const playerItem = logChild(
        services,
        llm,
        ["run", "--config", llmConfig],
        { cwd: runtime, env: childEnv },
        path.join(runDirectory, "qwen4.log"),
      );
      const outcome = await Promise.race([
        playerItem.exited.then((result) => ({ kind: "player", result })),
        stopped.then((reason) => ({ kind: "stop", reason })),
        serviceFailure.then((error) => ({ kind: "service", error })),
      ]);
      if (outcome.kind === "service") {
        if (outcome.error) throw outcome.error;
        return;
      }
      if (outcome.kind === "stop") {
        if (outcome.reason === "service-exit") {
          const error = await serviceFailure;
          if (error) throw error;
        }
        return;
      }
      const result = outcome.result;
      if (result.error || result.code !== 0)
        throw Error(`Qwen4 player exited unexpectedly; see ${path.join(runDirectory, "qwen4.log")}`);
      console.log("Qwen4 request budget complete; the round remains available until Ctrl+C.");
    }
    await waitForServices(stopped, serviceFailure);
  } catch (error) {
    if (!stopRequested || stopReason === "service-exit")
      throw Error(`${error.message} (private run records: ${runDirectory})`);
  } finally {
    await services.stop();
    process.removeListener("SIGINT", onInterrupt);
    process.removeListener("SIGTERM", onTerminate);
    cleanEphemeral(runDirectory);
  }
}

try {
  const options = parseArgs(process.argv.slice(2));
  if (options.help) console.log(usage());
  else await run(options);
} catch (error) {
  console.error(`station-ai: ${error.message}`);
  process.exitCode = 1;
}
