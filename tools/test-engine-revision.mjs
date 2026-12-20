import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const packRoot = fileURLToPath(new URL("..", import.meta.url));
const lintSh = fileURLToPath(new URL("./lint-engine-revision.sh", import.meta.url));

function gitEnv() {
  const env = { ...process.env };
  for (const key of ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR"]) {
    delete env[key];
  }
  return env;
}

function git(cwd, args) {
  const run = spawnSync("git", ["-C", cwd, ...args], { encoding: "utf8", env: gitEnv() });
  assert.equal(run.status, 0, `git ${args.join(" ")} failed:\n${run.stderr}`);
  return run.stdout.trim();
}

async function makeFixtureRepo(t) {
  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "engine-revision-test-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));

  const repo = join(scratch, "engine");
  await mkdir(repo);
  git(repo, ["init", "-q", "-b", "main"]);

  const commitArgs = ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"];
  await writeFile(join(repo, "file.txt"), "one\n");
  git(repo, ["add", "file.txt"]);
  git(repo, [...commitArgs, "commit", "-q", "-m", "first"]);
  const first = git(repo, ["rev-parse", "HEAD"]);

  // Side branch commit off `first`, not reachable from `main` HEAD.
  git(repo, ["checkout", "-q", "-b", "side"]);
  await writeFile(join(repo, "file.txt"), "side\n");
  git(repo, ["add", "file.txt"]);
  git(repo, [...commitArgs, "commit", "-q", "-m", "side"]);
  const side = git(repo, ["rev-parse", "HEAD"]);

  git(repo, ["checkout", "-q", "main"]);
  await writeFile(join(repo, "file.txt"), "two\n");
  git(repo, ["add", "file.txt"]);
  git(repo, [...commitArgs, "commit", "-q", "-m", "second"]);
  const head = git(repo, ["rev-parse", "HEAD"]);
  const headTree = git(repo, ["rev-parse", "HEAD^{tree}"]);

  return { scratch, repo, first, head, side, headTree };
}

function runLint({ pinFile, engine }) {
  const env = { ...gitEnv(), ENGINE_REVISION_FILE: pinFile };
  if (engine === undefined) {
    delete env.LUNATIC_ENGINE;
  } else {
    env.LUNATIC_ENGINE = engine;
  }
  return spawnSync("sh", [lintSh], { cwd: packRoot, encoding: "utf8", env });
}

test("passes when pinned revision is HEAD or an ancestor of HEAD", async (t) => {
  const { scratch, repo, first, head } = await makeFixtureRepo(t);
  const pinFile = join(scratch, "lunatic-revision");

  for (const [label, content, expected] of [
    ["exact HEAD with LF", `${head}\n`, head],
    ["ancestor commit with LF", `${first}\n`, first],
    ["exact HEAD without trailing LF", head, head],
  ]) {
    await writeFile(pinFile, content);
    const run = runLint({ pinFile, engine: repo });
    assert.equal(run.status, 0, `${label}: ${run.stderr}`);
    assert.match(run.stdout, new RegExp(`lint-engine-revision: ${expected} is reachable from HEAD \\(${head}\\)`));
  }
});

test("fails when pinned revision is absent, on another branch, or not a commit", async (t) => {
  const { scratch, repo, side, headTree } = await makeFixtureRepo(t);
  const pinFile = join(scratch, "lunatic-revision");

  for (const [label, sha, pattern] of [
    ["absent SHA", "0".repeat(40), /is not a commit in/],
    ["non-commit tree SHA", headTree, /is not a commit in/],
    ["unmerged side-branch commit", side, /is not reachable from HEAD/],
  ]) {
    await writeFile(pinFile, `${sha}\n`);
    const run = runLint({ pinFile, engine: repo });
    assert.notEqual(run.status, 0, `${label} must fail`);
    assert.match(run.stderr, pattern, `${label} stderr`);
  }
});

test("fails on missing or malformed revision pin files", async (t) => {
  const { scratch, repo, head } = await makeFixtureRepo(t);
  const missingFile = join(scratch, "missing-revision");
  const missingRun = runLint({ pinFile: missingFile, engine: repo });
  assert.notEqual(missingRun.status, 0, "missing pin file must fail");
  assert.match(missingRun.stderr, /missing or unreadable/);

  const dirPin = join(scratch, "dir-revision");
  await mkdir(dirPin);
  const dirRun = runLint({ pinFile: dirPin, engine: repo });
  assert.notEqual(dirRun.status, 0, "directory as pin file must fail");
  assert.match(dirRun.stderr, /missing or unreadable/);

  const pinFile = join(scratch, "lunatic-revision");
  const malformedCases = [
    ["empty file", ""],
    ["blank line", "\n"],
    ["short SHA", `${head.slice(0, 12)}\n`],
    ["uppercase hex", `${head.toUpperCase()}\n`],
    ["extra trailing newline", `${head}\n\n`],
    ["CRLF line ending", `${head}\r\n`],
    ["trailing space", `${head} \n`],
    ["leading space", ` ${head}\n`],
    ["comment line", `# pinned engine\n${head}\n`],
    ["non-hex 40 chars", `${"g".repeat(40)}\n`],
    ["embedded NUL", `${head}\0`],
  ];
  for (const [label, content] of malformedCases) {
    await writeFile(pinFile, content);
    const run = runLint({ pinFile, engine: repo });
    assert.notEqual(run.status, 0, `${label} must fail`);
    assert.match(run.stderr, /invalid .*want one lowercase 40-hex git revision/, `${label} stderr`);
  }
});

test("fails cleanly when engine directory is missing or not a git checkout", async (t) => {
  const { scratch, head } = await makeFixtureRepo(t);
  const pinFile = join(scratch, "lunatic-revision");
  await writeFile(pinFile, `${head}\n`);

  const missingEngine = runLint({ pinFile, engine: join(scratch, "no-such-engine") });
  assert.notEqual(missingEngine.status, 0);
  assert.match(missingEngine.stderr, /engine checkout not found/);

  // A plain directory inside this pack's target/ must not inherit the pack's own .git.
  const nonGit = join(scratch, "plain-dir");
  await mkdir(nonGit);
  const nonGitRun = runLint({ pinFile, engine: nonGit });
  assert.notEqual(nonGitRun.status, 0);
  assert.match(nonGitRun.stderr, /not a git checkout/);
});

test("tracked assets/lunatic-revision and CI workflow pin the engine without default-branch fallback", async () => {
  const pin = await readFile(join(packRoot, "assets/lunatic-revision"), "utf8");
  assert.match(pin, /^[0-9a-f]{40}\n$/, "assets/lunatic-revision is one lowercase 40-hex SHA with LF");

  const ci = await readFile(join(packRoot, ".github/workflows/ci.yml"), "utf8");
  assert.match(ci, /tales-from-space\/assets\/lunatic-revision/);
  assert.match(ci, /ref:\s*\$\{\{\s*steps\.engine-revision\.outputs\.revision\s*\}\}/);
  assert.doesNotMatch(ci, /no assets\/lunatic-revision/, "CI must not silently fall back to default branch");
});
