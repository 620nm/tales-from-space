#!/bin/sh
# This pack's gate, locally. The engine gate (`lunatic/tools/check.sh`)
# checks the ENGINE over its own demo and fixture packs and needs no
# content; everything it used to assert about THIS pack is here.
#
# THE ENGINE. Resolved as `tools/test.mjs` resolves it: `LUNATIC_ENGINE`,
# else the checkout beside this one. Every cargo verb runs in a subshell
# `cd "$ENGINE"` -- the engine's `.cargo/config.toml` (mold, the wasm
# cfg) is read from the CWD, so a cargo run from here would silently
# build with different flags and thrash the engine's target directory.
# The build itself stays in the engine's own `target/`; never set
# CARGO_TARGET_DIR.
#
# TWO GATES, ONE ENGINE. This gate NEVER writes the engine checkout's
# own served root: that one is the engine gate's demo bake. This pack's bake goes to
# `target/web` HERE and every headless subcommand reads it back with
# `--web`. Both gates also take the engine's machine gate lock (below),
# so on one box they run one after the other, never side by side.
#
# QUIET. One line per lane; a failing lane's whole log is printed at the
# end, and nothing else is. `VERBOSE=1 sh tools/check.sh` streams
# everything live instead.
#
# THE LOG FOLDER. Every run keeps its own folder under GATE_LOG_ROOT
# (default ~/.cache/lunatic-gate/logs), written by the engine's
# tools/gate/run-log.sh exactly as the engine gate writes its own: run.log
# names the head, its tree, the working tree the run saw and whether it
# was dirty, then every status line and the verdict; one <lane>.log per
# lane opens with the same head and tree. Nothing wipes it: it outlives
# `rm -rf target`, a removed worktree and the next run (the engine's
# docs/gates.md). Where the folder cannot be made the run says so and
# logs to target/gate/log, replaced by the next run.
# `sh tools/check.sh <substring>...` runs only the lanes whose names match.
#
# A SKIP MUST NEVER READ AS A PASS. A lane that cannot run says so by
# name, both where it would have run and in the closing
# SKIPPED, SO UNVERIFIED line. A lane whose prerequisite failed is
# BLOCKED -- unverified, not green and not red.
#
# ONE AT A TIME. A run claims $GATE.lock for its whole life and a second
# invocation sharing that state dir is REFUSED (exit 2): the two reset
# each other's bookkeeping, and a wiped failure is the same sin as a
# skip that reads as a pass. A second run with its own state dir
# (`GATE=$PWD/target/gate2 sh tools/check.sh ...`) queues instead.
#
# ONE PER MACHINE. Past its own state dir, a run waits for the engine's
# machine gate lock (its tools/gate/machine-lock.sh and docs/gates.md),
# shared with the engine gate, then runs at full width, dropping any
# throttle it inherited. The wait is bounded by GATE_WAIT seconds
# (default 240, 0 = forever); past it the run exits 75 as BUSY.
#
# THE FULL RUN IS THE LANDER'S. With no lane named, the run refuses
# (exit 2) unless GATE_LANDING=1 (or CI / GATE_PROBE is set); a builder
# names lanes. GATE_FAIL_FAST (default 1; 0 under GATE_LANDING=1): after
# the first FAIL no lane starts, each reads `omit` and the verdict names it
# OMITTED, SO UNVERIFIED (the engine's docs/gates.md). Lanes in flight
# finish, and specs stop taking new files (`test --fail-fast`).
#
# CONCURRENT LANES. The six pre-build lints run beside build and bake;
# after bake, content, hints, maps, lint-assets, roster then placeable,
# and pack-ui-build then pack-node run side by side. Everything from
# ui-fixture-drift on runs one at a time, in order. VERBOSE=1 runs all
# of it one at a time, so the streamed output stays readable. Once
# `build` passed, lanes invoke the built engine binaries directly.
set -e
cd "$(dirname "$0")/.."
PACK=$PWD

# The pack is the subject here, so it is named absolutely and exported:
# `tools/dev.mjs` demands an absolute one, and the engine's three shared
# lints read the pack out of the environment.
if [ ! -f "$PACK/mod.toml" ]; then
  echo "$PACK holds no mod.toml: this is not the content pack" >&2
  exit 1
fi

ENGINE=${LUNATIC_ENGINE:-$PACK/../lunatic}
ENGINE=$(CDPATH= cd -- "$ENGINE" 2>/dev/null && pwd) || ENGINE=
if [ -z "$ENGINE" ] || [ ! -f "$ENGINE/Cargo.toml" ] || [ ! -f "$ENGINE/tools/check.sh" ]; then
  echo "Set LUNATIC_ENGINE or pass the absolute engine checkout path." >&2
  echo "  e.g. LUNATIC_ENGINE=/absolute/path/to/lunatic sh tools/check.sh" >&2
  exit 1
fi
for tool in tools/luau.mjs tools/lint-units.sh tools/lint-tree.sh tools/lint-terms.sh \
  tools/world-pointer-live.mjs tools/ui-lab/push-motion-live.mjs \
  tools/gate/run-log.sh tools/gate/placeable.sh; do
  [ -f "$ENGINE/$tool" ] && continue
  echo "$ENGINE/$tool is missing: that engine checkout cannot run this gate" >&2
  exit 1
done

export LUNATIC_PACK=$PACK
export LUNATIC_ENGINE=$ENGINE

set +e   # every lane reports its own status; see run() below.

# Overridable so a second run can keep its own logs and bookkeeping.
GATE=${GATE:-$PACK/target/gate}
LOCK=$GATE.lock
VERBOSE=${VERBOSE:-0}
ONLY=$*
PACK_LANES="luau middle-pin lint-units tree-shape terms doc-budget build bake content hints maps lint-assets roster placeable pack-ui-build pack-node ui-fixture-drift specs ui-shots world-pointer push-motion lobby-live"

# want NAME -- whether this run selected the lane NAME.
want() {
  [ -z "$ONLY" ] && return 0
  for pat in $ONLY; do
    case "$1" in *"$pat"*) return 0 ;; esac
  done
  return 1
}

# Every selector must match before a lock or any lane work starts.
for selector in $ONLY; do
  matched=0
  for lane in $PACK_LANES; do
    case "$lane" in *"$selector"*) matched=1; break ;; esac
  done
  if [ "$matched" -eq 0 ]; then
    printf 'unknown lane: %s\nvalid lanes: %s\n' "$selector" "$PACK_LANES" >&2
    exit 1
  fi
done

# A full run is the lander's: one per landing batch on the merged tip.
# Builders name the lanes their change touches.
if [ -z "$ONLY" ] && [ "${GATE_LANDING:-0}" != 1 ] && [ -z "${GATE_PROBE:-}" ] &&
  [ -z "${CI:-}" ]; then
  {
    echo "a full pack gate is the lander's: GATE_LANDING=1 sh tools/check.sh"
    echo "  while building, run only the lanes your change touches: sh tools/check.sh <lane>..."
    echo "  lanes: $PACK_LANES"
    echo "  strict Luau: node \"\$LUNATIC_ENGINE/tools/luau.mjs\" check \"\$PWD\""
    echo "  focused specs by name: README.md §Specs"
  } >&2
  exit 2
fi
# An explicit GATE_FAIL_FAST wins; a landing run reports every failure.
if [ -z "${GATE_FAIL_FAST:-}" ]; then
  if [ "${GATE_LANDING:-0}" = 1 ]; then GATE_FAIL_FAST=0; else GATE_FAIL_FAST=1; fi
fi

# Node tests and the lint of native shot artifacts use the engine's esbuild.
if { want pack-node || want ui-shots; } && [ ! -d "$ENGINE/pack-ui/node_modules" ]; then
  echo "$ENGINE/pack-ui/node_modules is missing: the engine's node tooling is not installed" >&2
  echo "  npm --prefix \"$ENGINE/pack-ui\" ci" >&2
  exit 1
fi
# This pack's served document root: the whole bake, inside this
# repository, never the engine's. Read back by every headless
# subcommand and by both live browser runners as `--web`. Overridable
# so a check of this gate can point it at a scratch root, and REFUSED
# inside the engine, which makes the promise above enforced rather
# than merely written down.
PACK_WEB=${PACK_WEB:-$PACK/target/web}
case $PACK_WEB in
  "$ENGINE" | "$ENGINE"/*)
    echo "PACK_WEB=$PACK_WEB is inside the engine checkout: that root is the engine gate's" >&2
    exit 1
    ;;
esac
BAKED_ATLAS=$PACK_WEB/assets/atlas.ron
# The roster document the `roster` lane writes -- stdout only, since
# that lane's stderr carries an unbaked NOTE. Read by `placeable`
# (crates/lunatic-client-app/tests/placeable.rs) and by the pack's own node
# checks over the served roster, which fail hard when it is unreadable.
ROSTER=$GATE/roster.json
# Both are this gate's OUTPUTS, never its inputs, and each is exported
# only once THIS run has produced what it names: a reader handed a path
# is handed a promise, and a promise kept by an earlier run's leftovers
# is how a filtered run reads yesterday's content as today's.
unset LUNATIC_ROSTER
unset LUNATIC_PACK_WEB

# `mkdir` is the atomic claim on every shell this runs under, Git Bash
# included; `kill -0` then tells a live holder from a lock some killed
# run left behind.
alive() { kill -0 "$1" 2>/dev/null; }

read_lock_owner() {
  lock_pid= lock_started= lock_lanes=
  [ -f "$LOCK/owner" ] || return 1
  { read -r lock_pid; read -r lock_started; read -r lock_lanes; } < "$LOCK/owner"
  [ -n "$lock_pid" ]
}

take_lock() {
  mkdir "$LOCK" 2>/dev/null || return 1
  printf '%s\n%s\n%s\n' "$$" "$(date '+%Y-%m-%d %H:%M:%S')" "${ONLY:-all lanes}" \
    > "$LOCK/owner"
  LOCK_HELD=1
}

refuse_second_run() {
  echo "a gate is already running here: pid $lock_pid, started $lock_started, lanes: $lock_lanes" >&2
  echo "  wait for it; a run with its own state dir (GATE=\$PWD/target/gate2) queues behind it" >&2
  exit 2
}

LOCK_HELD=0
mkdir -p "$GATE"
if ! take_lock; then
  if read_lock_owner; then
    alive "$lock_pid" && refuse_second_run
  else
    # A holder that just won the mkdir writes `owner` a moment later, so
    # only a lock still unreadable after that moment is abandoned.
    sleep 1
    read_lock_owner && alive "$lock_pid" && refuse_second_run
  fi
  echo "stale gate lock (pid ${lock_pid:-unknown} is gone): taking it over" >&2
  rm -rf "$LOCK"
  take_lock || { echo "cannot claim $LOCK" >&2; exit 2; }
fi

# Releasing checks the owner back: a run that had its lock taken from it
# must not delete the successor's.
release_lock() {
  if [ "$LOCK_HELD" = 1 ]; then
    LOCK_HELD=0
    read_lock_owner && [ "$lock_pid" != "$$" ] && return 0
    rm -rf "$LOCK"
  fi
}
. "$ENGINE/tools/gate/run-log.sh"
. "$ENGINE/tools/gate/placeable.sh"
# Lanes green before on these exact inputs are kept, not rerun ($ENGINE's
# tools/gate/carry.sh, docs/gates.md "Kept gates"). The lanes whose output
# others read always run: the build, the bake, the roster document and the
# compiled interface. An engine without carry.sh keeps nothing.
CARRY_PRODUCERS="build bake roster pack-ui-build"
# What these lanes run against beyond this pack's own tree: the engine's
# checkout and compiled GUI web bundle, plus its pack-ui install and toolchain.
# An unknown engine tree keeps nothing.
pack_carry_inputs() {
  (cd "$ENGINE" && prov_snapshot && carry_checkout engine) &&
    carry_files 'engine target/gui-web' "$ENGINE/target/gui-web" &&
    carry_files 'engine pack-ui/node_modules' "$ENGINE/pack-ui/node_modules/.package-lock.json"
}
CARRY_EXTRA=pack_carry_inputs
CARRY_TOOLCHAIN_DIR=$ENGINE
if [ -f "$ENGINE/tools/gate/carry.sh" ]; then
  . "$ENGINE/tools/gate/carry.sh"
else
  carry_open() { KEPT=$RUN_DIR/kept; : > "$KEPT"; run_log_note "kept gates: none ($ENGINE has no tools/gate/carry.sh)"; }
  carry_kept() { return 1; }
  carry_green() { :; }
  carry_seal() { :; }
fi
# spawn COMMAND... -- run it in the background (inline under VERBOSE=1);
# join_spawned waits for every spawned command. A spawned lane reports
# through this run's files, never its exit status or variables.
SPAWNED=
spawn() {
  if [ "$VERBOSE" = 1 ]; then
    "$@"
    return 0
  fi
  (trap - EXIT INT TERM; LOCK_HELD=0 MACHINE_LOCK_HELD=0; "$@") &
  SPAWNED="$SPAWNED $!"
}
join_spawned() {
  for pid in $SPAWNED; do wait "$pid"; done
  SPAWNED=
}
# An interrupted run stops what it spawned (best effort: a lane's own
# child finishes its command and is not waited for).
spawn_stop() {
  [ -z "$SPAWNED" ] || kill $SPAWNED 2>/dev/null
  return 0
}
trap release_lock EXIT
trap 'spawn_stop; run_log_interrupted SIGINT; carry_seal; release_lock; exit 130' INT
trap 'spawn_stop; run_log_interrupted SIGTERM; carry_seal; release_lock; exit 143' TERM

# See ONE PER MACHINE above. An engine older than the lock has none to
# take; the run says so and goes ahead, since the lock guards the box's
# load, not what any lane proves.
if [ -f "$ENGINE/tools/gate/machine-lock.sh" ]; then
  . "$ENGINE/tools/gate/machine-lock.sh"
  trap 'machine_lock_release; release_lock' EXIT
  trap 'spawn_stop; run_log_interrupted SIGINT; machine_lock_release; carry_seal; release_lock; exit 130' INT
  trap 'spawn_stop; run_log_interrupted SIGTERM; machine_lock_release; carry_seal; release_lock; exit 143' TERM
  machine_lock_acquire "pack gate in $PACK (engine $ENGINE): ${ONLY:-all lanes}"
  gate_full_width
else
  echo "note  $ENGINE has no tools/gate/machine-lock.sh: no machine gate lock taken"
fi

# See THE LOG FOLDER above. Taken once the machine lock is held, so a
# queued run records the tree it actually checks, not the one it queued
# on. It sets LOGS and RUN_LOG.
run_log_open "${ONLY:-all lanes}"

# The verdict counts THIS run's failures out of THIS run's files, so
# nothing reaching into a shared $GATE can turn a red run green by
# truncating a file it shares.
RUN_DIR=$GATE/run.$$
FAILED=$RUN_DIR/failed
BLOCKED=$RUN_DIR/blocked
SKIPPED=$RUN_DIR/skipped
# Under fail fast: `stop` names the first lane that failed, and `omitted`
# every lane not started after it.
STOP=$RUN_DIR/stop
OMITTED=$RUN_DIR/omitted
# The lanes that actually executed and passed. The closing banner names
# these and nothing else: a selection is not a verdict, and a run whose
# every selected lane was blocked or skipped verified nothing at all.
RAN=$RUN_DIR/ran
rm -rf "$RUN_DIR"
# An earlier run's roster document describes an earlier tree. Nothing
# may read one, so it goes before any lane can be tempted by it.
rm -f "$ROSTER"
for dir in "$GATE"/run.*; do
  [ -d "$dir" ] || continue
  alive "${dir##*/run.}" || rm -rf "$dir"
done
mkdir -p "$LOGS" "$RUN_DIR"
: > "$FAILED"
: > "$BLOCKED"
: > "$OMITTED"
: > "$RAN"
carry_open "$GATE/carry"

# Sub-second timings need GNU date; a shell without %N still gets whole
# seconds rather than nothing.
case "$(date +%N 2>/dev/null)" in
  '' | *[!0-9]*) NS=0 ;;
  *) NS=1 ;;
esac
now_ms() {
  if [ "$NS" = 1 ]; then
    date +%s%N | awk '{ print substr($0, 1, length($0) - 6) }'
  else
    echo "$(( $(date +%s) * 1000 ))"
  fi
}
took() { awk -v ms="$1" 'BEGIN { printf "%.1fs", ms / 1000 }'; }

# status_line FORMAT ARGS... -- one lane line, shown and recorded.
status_line() {
  printf "$@"
  printf "$@" >> "$RUN_LOG"
}

# run NAME COMMAND... -- one status line, output to a log, status returned.
# A lane green on these inputs before is kept instead. While it runs,
# SKIPPED is its own file, so the skips it declares are kept with its green.
run() {
  name=$1
  shift
  want "$name" || return 0
  carry_kept "$name" && return 0
  stopped "$name" && return 1
  start=$(now_ms)
  SKIPPED=$RUN_DIR/skipped.$name
  : > "$SKIPPED"
  rm -f "$RUN_DIR/lane-skip.$name"
  if [ "$VERBOSE" = 1 ]; then
    printf '\n== %s ==\n' "$name"
    "$@"
    rc=$?
  else
    { run_log_stamp "$name"; "$@"; } > "$LOGS/$name.log" 2>&1
    rc=$?
  fi
  SKIPPED=$RUN_DIR/skipped
  cat "$SKIPPED.$name" >> "$SKIPPED"
  elapsed=$(took "$(( $(now_ms) - start ))")
  if [ "$rc" -eq 0 ] && [ -f "$RUN_DIR/lane-skip.$name" ]; then
    status_line 'skip  %-22s %8s  (%s)\n' "$name" "$elapsed" \
      "$(cat "$RUN_DIR/lane-skip.$name")"
  elif [ "$rc" -eq 0 ]; then
    status_line 'ok    %-22s %8s\n' "$name" "$elapsed"
    printf '%s\n' "$name" >> "$RAN"
    carry_green "$name" "$SKIPPED.$name"
  else
    status_line 'FAIL  %-22s %8s\n' "$name" "$elapsed"
    lane_failed "$name" "$rc"
  fi
  return "$rc"
}

# lane_failed NAME RC -- NAME is red. Under fail fast the first failure
# (never an inconclusive 75) writes `stop`; `mkdir` claims it atomically
# and the rename publishes it whole.
lane_failed() {
  printf '%s\n' "$1" >> "$FAILED"
  [ "$GATE_FAIL_FAST" = 1 ] && [ "$2" != 75 ] || return 0
  mkdir "$STOP.claim" 2>/dev/null || return 0
  printf '%s\n' "$1" > "$STOP.new" && mv "$STOP.new" "$STOP"
}

# stopped NAME -- true, with an `omit` line, once fail fast stopped this
# run: NAME is not started, and it is unverified, never red.
stopped() {
  [ -f "$STOP" ] || return 1
  status_line 'omit  %-22s %8s  (stopped after %s failed)\n' "$1" - "$(cat "$STOP")"
  printf '%s\n' "$1" >> "$OMITTED"
}

# skip NAME REASON PHRASE -- this lane cannot run here. It prints like a
# status line and its PHRASE reaches the closing banner, so a lane that
# did not execute is never counted as one that passed.
skip() {
  want "$1" || return 0
  stopped "$1" && return 0
  status_line 'skip  %-22s %8s  (%s)\n' "$1" - "$2"
  printf '%s\n' "$3" >> "$SKIPPED"
}

# lane_skip NAME REASON PHRASE -- from inside a `run` lane that found it
# cannot verify anything here: `run` prints it as `skip`, never `ok`,
# and neither counts it as ran nor carries it green.
lane_skip() {
  printf '%s\n' "$2" > "$RUN_DIR/lane-skip.$1"
  printf '%s\n' "$3" >> "$SKIPPED"
}

# note NAME WHAT -- something a lane is doing that a reader would not
# assume from a green line, such as reading art this run did not bake.
note() {
  status_line 'note  %-22s %8s  (%s)\n' "$1" - "$2"
}

# blocked NAME REASON -- a prerequisite failed before this lane ran. It
# lands in this run's `blocked`, never its `failed`: a lane that never
# ran is unverified, not red.
blocked() {
  want "$1" || return 0
  stopped "$1" && return 0
  status_line 'BLOCKED %-22s %8s  (%s)\n' "$1" - "$2"
  printf '%s\n' "$1" >> "$BLOCKED"
}

# gated REASON NAME COMMAND... -- run it, or mark it BLOCKED by REASON.
# An empty REASON means the prerequisite held.
gated() {
  reason=$1
  name=$2
  shift 2
  if [ -z "$reason" ]; then
    run "$name" "$@"
    return $?
  fi
  blocked "$name" "$reason"
  return 0
}

# Every cargo verb: the engine's workspace, built with the engine's own
# cargo configuration and into the engine's own target directory.
engine_cargo() {
  (cd "$ENGINE" && cargo "$@")
}
# The engine binaries every lane runs, built in ONE selection: cargo
# unifies dependency features across it, so `-p lunatic-server` alone is a
# different binary. The server and the xtask its specs run UI gestures in
# (`xtask spec-ui`) share one build, never an older xtask beside a newer server.
ENGINE_PACKAGES="-p lunatic-server -p lunatic-gateway -p xtask"
ENGINE_BUILT=0
# engine_built -- true once THIS run's `build` passed; otherwise it builds
# that selection now (a no-op when fresh), so a filtered run never reads
# a stale binary.
engine_built() {
  [ "$ENGINE_BUILT" = 1 ] ||
    engine_cargo build -q --manifest-path "$ENGINE/Cargo.toml" $ENGINE_PACKAGES
}
# engine_bin NAME -- the path of the built binary NAME.
engine_bin() {
  case ${CARGO_TARGET_DIR:-} in
    '') eb_dir=$ENGINE/target ;;
    /* | [A-Za-z]:*) eb_dir=$CARGO_TARGET_DIR ;;
    *) eb_dir=$ENGINE/$CARGO_TARGET_DIR ;;
  esac
  eb_bin=$eb_dir/debug/$1
  [ -f "$eb_bin.exe" ] && eb_bin=$eb_bin.exe
  printf '%s\n' "$eb_bin"
}
# The binaries invoked directly from the engine checkout, as `cargo run`
# would: concurrent lanes never wait on cargo's target-directory lock.
server() {
  engine_built && (cd "$ENGINE" && "$(engine_bin lunatic-server)" "$@")
}
xtask() {
  engine_built && (cd "$ENGINE" && "$(engine_bin xtask)" "$@")
}

# ---------------------------------------------------------------- lanes

# Strict Luau over every trusted source this pack ships (AGENTS.md,
# "Content design rules"): the one check that needs no build at all.
lane_luau() {
  run luau node "$ENGINE/tools/luau.mjs" check "$PACK"
}

middle_pin() {
  # `middle` is the client's dedicated ranged-tool flag. Pin the exact
  # declaring set; any mention counts, including comments, so another
  # item opts in only when this list changes deliberately.
  want='content/items/tools/fire_extinguisher.luau
content/items/vessels/spray_bottle.luau
content/items/weapons/smg.luau'
  middle_mentions=$(grep -rln "[\"']middle[\"']" content/items/) || {
    middle_scan_rc=$?
    [ "$middle_scan_rc" -eq 1 ] || return "$middle_scan_rc"
  }
  got=$(printf '%s\n' "$middle_mentions" | LC_ALL=C sort) || return $?
  [ "$got" = "$want" ] || {
    echo "middle-pin: want exactly the items mentioning \"middle\":" >&2
    echo "--- want" >&2
    printf '%s\n' "$want" >&2
    echo "--- got" >&2
    printf '%s\n' "${got:-(none)}" >&2
    return 1
  }
}

# One spelling per unit across this pack's content/ and tests/. The
# script prints its no-pack branch and exits 0, which under a quiet gate
# would land beneath a green banner -- here that branch is a FAILURE,
# because a pack half that did not run is not a pack that passed.
lint_units_check() {
  sh "$ENGINE/tools/lint-units.sh" > "$GATE/lint-units.out" 2>&1
  rc=$?
  cat "$GATE/lint-units.out"
  if grep -q 'the pack went unchecked' "$GATE/lint-units.out"; then
    echo "lint-units never read this pack: an unrun half is not a pass" >&2
    rc=1
  fi
  return $rc
}

# The three lints the engine owns and this pack is scanned by
# (`lint-units`, `tree-shape`, `terms`): README.md's tree-debt table and
# the `pack:` rows of the engine's docs/architecture/vocabulary.md.
# `terms` scans only this pack where the engine's lint can (`--pack-only`);
# the engine gate checks the engine half.
terms_check() {
  if grep -q -- '--pack-only' "$ENGINE/tools/lint-terms.sh"; then
    sh "$ENGINE/tools/lint-terms.sh" --pack-only
  else
    sh "$ENGINE/tools/lint-terms.sh"
  fi
}

# Every AGENTS.md and docs/**/*.md is read whole, so each stays at most 200
# lines (AGENTS.md §Code Organization). The engine's tools/lint-agents.sh
# checks only the engine tree it lives in, so this pack counts its own.
doc_budget_check() {
  rc=0
  docs=$(cd "$PACK" && git ls-files --cached --others --exclude-standard -- \
    'AGENTS.md' '*/AGENTS.md' 'docs/*.md') || return 1
  docs=$(printf '%s\n' "$docs" | grep -v '^docs/reports/')
  if [ -z "$docs" ]; then
    echo "doc-budget: no docs listed" >&2
    return 1
  fi
  for f in $docs; do
    [ -f "$PACK/$f" ] || continue
    lines=$(awk 'END { print NR }' "$PACK/$f")
    if [ "$lines" -gt 200 ]; then
      echo "$f: $lines lines > 200 budget (move detail to a referenced topic doc)" >&2
      rc=1
    fi
  done
  return $rc
}

# This pack's art, baked into this repository's own served root. Needs
# LUNATIC_TG for the tg-sourced sheets `assets/tg-revision` pins. One
# bake covers every domain this pack publishes, fonts included
# (crates/xtask/src/pipeline.rs, `Domain::ALL`), so `assets/fonts/`
# needs no verb of its own.
bake_check() {
  xtask bake-atlas --content "$PACK/assets" --web "$PACK_WEB"
}

# This pack's interface, compiled against that engine's SDK by the
# engine's Rust build (no node). It reads this pack's bake through
# `--web`: every face `ui/fonts.json` declares must already be published
# as an object in `$PACK_WEB/assets/obj`, or the build fails naming the
# font (the engine's crates/xtask/src/ui/package.rs, `pack_fonts`).
pack_ui_build_check() {
  xtask build-ui --pack "$PACK" --web "$PACK_WEB"
}

# The binaries the live browser runners launch with `--no-build`, and
# the baker every content lane goes through.
build_check() {
  engine_cargo build -q --manifest-path "$ENGINE/Cargo.toml" $ENGINE_PACKAGES
}

# One roster run serves both readers. Only stdout is the document: the
# subcommand writes an unbaked-atlas NOTE to stderr, which stays in this
# lane's log rather than in the JSON.
roster_check() {
  server roster "$PACK" --web "$PACK_WEB" > "$ROSTER"
}

# Whether the engine's palette test can be pointed at a web root. Until
# it can, its ART half reads `Atlas::baked()`, which resolves the ENGINE
# checkout's own served root at COMPILE time
# (crates/lunatic-client/src/delivery.rs, `repo_web_root`) -- the wrong
# pack's bake here. The probe reads the file that would read the
# variable, so this arms itself with the engine change and needs no
# edit here.
placeable_reads_a_web_root() {
  grep -q LUNATIC_WEB_ROOT "$ENGINE/crates/lunatic-client-app/tests/placeable.rs" 2>/dev/null
}

# Is what this pack declares actually offered in the map editor? The
# server dumps the roster it would serve and a client test builds the
# palette the browser builds. Where the art half cannot reach this
# pack's bake, the RUNNER declares that skip by name and the shape
# rules over this pack's roster still run.
#
# Workspace selection lives in `$ENGINE/tools/gate/placeable.sh`
# (`placeable_nextest`), which excludes `lunatic-gui`
# (the engine's docs/gates/gui-lane.md).
placeable_check() {
  if placeable_reads_a_web_root; then
    placeable_nextest LUNATIC_ROSTER="$ROSTER" LUNATIC_WEB_ROOT="$PACK_WEB"
  else
    echo "placeable art rule (the test reads the engine checkout's own bake, not --web)" \
      >> "$SKIPPED"
    placeable_nextest LUNATIC_ROSTER="$ROSTER" LUNATIC_PLACEABLE_NO_ATLAS=1
  fi
}

# Every map round-trips, and every `tests/maps/` fixture is named with
# the specs that boot it (tools/map-fixture-coverage.mjs). An engine
# whose `maps` never walks `tests/maps/` is a failure, not a pass: its
# count must be printed and must be every fixture on disk.
map_fixture_check() {
  node "$PACK/tools/map-fixture-coverage.mjs" || return $?
  server maps "$PACK" --web "$PACK_WEB" > "$GATE/maps.out" 2>&1
  rc=$?
  cat "$GATE/maps.out"
  [ "$rc" -eq 0 ] || return "$rc"
  want_fixtures=$(find "$PACK/tests/maps" -maxdepth 1 -name '*.ron' 2>/dev/null | wc -l)
  got_fixtures=$(sed -n 's/.*tests\/maps: \([0-9][0-9]*\) checked.*/\1/p' "$GATE/maps.out")
  if [ "$got_fixtures" != "$((want_fixtures))" ]; then
    echo "maps checked ${got_fixtures:-no} tests/maps/ fixtures; $((want_fixtures)) are on disk" >&2
    return 1
  fi
}

# The whole spec run, then its `--json` report read back: each named
# fixture spec ran exactly once, passed, and booted its fixture (an
# untruncated `maps_loaded`).
# The specs run on the engine's debug build (`server`), so every tick
# checks the custody invariant: each announced item holder is the
# world's (the engine's docs/ledger/items.md §Custody).
#
# The last run's report is kept as `spec-order.json` and schedules the
# next run slowest file first (the engine's `test --order-by`), so the
# longest spec never starts last. It is a scheduling hint only: never a
# verdict, and an engine without the flag runs in path order. Under fail
# fast the run takes no new spec after the first failure (`--fail-fast`).
#
# spec_takes FLAG -- whether that engine's `test` subcommand parses FLAG.
spec_takes() {
  grep -rqF -- "\"$1\"" "$ENGINE/crates/lunatic-server/src" 2>/dev/null
}
spec_fixture_check() {
  report=$GATE/spec-results.json
  order=$GATE/spec-order.json
  rm -f "$report"
  set -- --web "$PACK_WEB" --json "$report"
  if spec_takes --order-by && [ -f "$order" ]; then
    set -- "$@" --order-by "$order"
  fi
  if [ "$GATE_FAIL_FAST" = 1 ] && spec_takes --fail-fast; then
    set -- "$@" --fail-fast
  fi
  (export LUNATIC_CUSTODY_INVARIANT=1; server test "$PACK" "$@")
  rc=$?
  # A run fail fast cut short times only part of the specs: no hint.
  if [ "$rc" -eq 0 ] || [ "$GATE_FAIL_FAST" != 1 ]; then
    [ -f "$report" ] && cp "$report" "$order"
  fi
  [ "$rc" -eq 0 ] || return "$rc"
  node "$PACK/tools/map-fixture-coverage.mjs" "$report" || return $?
  . "$PACK/tests/fixtures/observer-lens/specs.sh" || return $?
  observer_lens_fixture_check
  rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  . "$PACK/tests/fixtures/crossing-items/specs.sh" || return $?
  crossing_items_fixture_check
}

# ---------------------------------------------------- browser lanes

browser_skip() {
  node -e "import(require('node:url').pathToFileURL('$ENGINE/tools/ui-lab/cdp.mjs').href).then(async (m) => process.exit(await m.findChrome() ? 0 : 1))" \
    || { echo "no Chromium (set CHROME)"; return; }
}

# The live pair serves this pack's bake through the ENGINE's compiled GUI
# web bundle, so its wasm module and entrypoint must exist.
live_pair_skip() {
  [ -f "$ENGINE/target/gui-web/gui_bg.wasm" ] \
    || { echo "no compiled GUI client (sh $ENGINE/tools/build-gui-web.sh)"; return; }
  [ -f "$ENGINE/target/gui-web/index.html" ] \
    || { echo "no GUI web entrypoint (sh $ENGINE/tools/build-gui-web.sh)"; return; }
  browser_skip
}

# Trusted pointer input and a held shove, in the real client against
# THIS pack's bake. Artifacts land under this repository's target/, so a
# concurrent engine gate's runs are never overwritten.
world_pointer_check() {
  env WORLD_POINTER_OUTPUT="$GATE/world-pointer-live" \
    node "$ENGINE/tools/world-pointer-live.mjs" \
    "$PACK/tests/fixtures/world-pointer.json" --web "$PACK_WEB"
}
push_motion_check() {
  env PUSH_MOTION_OUTPUT="$GATE/push-motion-live" \
    node "$ENGINE/tools/ui-lab/push-motion-live.mjs" \
    "$PACK/tests/fixtures/push-motion.json" --web "$PACK_WEB"
}

# ------------------------------------------------- windowless UI shots

# The windowless shot tool draws with the GPUI client, whose gates run
# on Linux only (the engine's docs/gates/gui-lane.md).
ui_shot_skip() {
  host=$(uname -s 2>/dev/null)
  [ "$host" = Linux ] || echo "windowless UI shots run on Linux only; host is ${host:-unknown}"
}

# Every disclosed-view fixture this pack ships, drawn windowless by the
# engine's ui_shot through the real coordinator and guests: a guest fault,
# failed step expectation, geometry difference, contact/OOC overlap, or missing,
# half or orphaned baseline fails the lane. Exit 3 is the tool's no-adapter code
# (the engine's docs/pack-ui/windowless-shots.md): the lane reads `skip`,
# never `ok`.
# After each audience draw, test-ui-fixtures lints the saved initial package
# trees against their bundles; the required primary is nonempty, an addon may be null.
ui_shots_check() {
  rm -rf "$GATE/ui-shots" "$GATE/ui-shots-staff"
  rm -f "$GATE/ui-shots-staff.out"
  ui_shot_pass "$PACK/ui/fixtures" "$GATE/ui-shots"
  rc=$?
  [ "$rc" -eq 3 ] && return 0
  [ "$rc" -eq 0 ] || return "$rc"
  LUNATIC_ENGINE="$ENGINE" node "$PACK/tools/test-ui-fixtures.mjs" \
    --initial-trees "$GATE/ui-shots" --audience ordinary || return $?
  if [ -d "$PACK/ui/staff/fixtures" ]; then
    ui_shot_pass "$PACK/ui/staff/fixtures" "$GATE/ui-shots-staff" --audience staff
    rc=$?
    [ "$rc" -eq 3 ] && return 0
    [ "$rc" -eq 0 ] || return "$rc"
    LUNATIC_ENGINE="$ENGINE" node "$PACK/tools/test-ui-fixtures.mjs" \
      --initial-trees "$GATE/ui-shots-staff" --audience staff || return $?
  fi
  node "$PACK/tools/ui-geometry-check.mjs" "$GATE/ui-shots"
}

# ui_shot_pass FIXTURES OUT [ARGS...] -- one ui_shot check, its output
# kept beside OUT and echoed into the lane log. Exit 3 declares the whole
# lane skipped and returns 3 for the caller to stop.
ui_shot_pass() {
  fixtures=$1
  out=$2
  shift 2
  rm -f "$out.out"
  engine_cargo run -q --manifest-path "$ENGINE/Cargo.toml" -p lunatic-gui \
    --features shots --bin ui_shot -- \
    "$fixtures" --out "$out" --pack "$PACK" --web "$PACK_WEB" "$@" \
    --check > "$out.out" 2>&1
  rc=$?
  cat "$out.out"
  if [ "$rc" -eq 3 ]; then
    lane_skip ui-shots "no headless GPU adapter" \
      "panel pictures and geometry (no headless GPU adapter)"
    return 3
  fi
  return "$rc"
}

# The generated fixtures whose recorded geometry the drift render must
# judge, never skip: both views (panel and `.editor` sheet) of each are
# recorded under `generated/baselines/` (the engine's `load_recorded`).
RECORDED_GENERATED="canister-filled-open thermomachine/fullupgrade"
recorded_generated_check() {
  rg_rc=0
  for rg_name in $RECORDED_GENERATED; do
    for rg_view in '' .editor; do
      for rg_kind in rects lines; do
        rg_file=$PACK/ui/fixture-cases/generated/baselines/$rg_name$rg_view.$rg_kind.json
        [ -f "$rg_file" ] && continue
        echo "$rg_file is missing: $rg_name must be judged against recorded geometry" >&2
        rg_rc=1
      done
    done
  done
  return "$rg_rc"
}

# Generated fixtures match fresh `ui-fixture` bytes (its captures run this
# run's server through `--server`) and render through GPUI, judged against
# recorded geometry wherever it exists.
ui_fixture_drift_check() {
  recorded_generated_check || return $?
  engine_built || return $?
  xtask ui-fixture "$PACK" --manifest --check \
    --out-dir "$PACK/ui/fixture-cases/generated" --web "$PACK_WEB" \
    --server "$(engine_bin lunatic-server)" || return $?
  rm -rf "$GATE/ui-fixture-drift-shots"
  engine_cargo run -q --manifest-path "$ENGINE/Cargo.toml" -p lunatic-gui \
    --features shots --bin ui_shot -- \
    "$PACK/ui/fixture-cases/generated" --out "$GATE/ui-fixture-drift-shots" \
    --pack "$PACK" --web "$PACK_WEB" --check --allow-missing-baselines
  rc=$?
  if [ "$rc" -eq 3 ]; then
    lane_skip ui-fixture-drift "no headless GPU adapter" \
      "generated fixture rendering (no headless GPU adapter)"
    return 0
  fi
  return "$rc"
}

# ------------------------------------------------------------- the run

gate_start=$(now_ms)

# The lints need no build: they run beside it and the bake, joined before
# anything reads the bake.
spawn lane_luau
spawn run middle-pin middle_pin
spawn run lint-units lint_units_check
spawn run tree-shape sh "$ENGINE/tools/lint-tree.sh"
spawn run terms terms_check
spawn run doc-budget doc_budget_check

run build build_check || BUILD="build failed"
# `run` is also true for a lane it did not run: only a build THIS run
# executed lets the lanes skip cargo.
grep -qx build "$RAN" && ENGINE_BUILT=1

# The bake this run's content lanes read. A filtered run that did not
# select `bake` may legitimately reuse the last one -- that is the fast
# path while iterating on one lane -- but it says so and dates it, so a
# green line is never mistaken for art this run produced. With no bake
# at all, every lane that reads one BLOCKS by name.
BAKE=$BUILD
# Every lane that reads the bake, so the reuse note is told to a run
# that cares and withheld from one that does not.
wants_the_bake() {
  for reader in content maps lint-assets roster placeable pack-node specs \
    ui-fixture-drift ui-shots world-pointer push-motion; do
    want "$reader" && return 0
  done
  return 1
}
if want bake; then
  if [ -n "$BUILD" ]; then
    blocked bake "$BUILD"
  elif run bake bake_check; then
    BAKE=
    BAKE_FRESH=1
  else
    BAKE="bake failed"
  fi
fi
if [ -z "$BAKE" ]; then
  if [ ! -f "$BAKED_ATLAS" ]; then
    BAKE="nothing baked in $PACK_WEB (sh tools/check.sh bake)"
  else
    if [ -z "$BAKE_FRESH" ] && wants_the_bake; then
      note bake "reusing the bake of $(date -r "$BAKED_ATLAS" '+%Y-%m-%d %H:%M' \
        2>/dev/null || echo 'an earlier run')"
    fi
    export LUNATIC_PACK_WEB=$PACK_WEB
  fi
fi
join_spawned

# The roster document is promised to its readers only once THIS run has
# written it: a reader handed the path must never be handed a file an
# earlier run left behind. `roster.done` tells the interface chain the
# roster lane has settled, whatever its outcome.
roster_chain() {
  if want roster; then
    if [ -n "$BAKE" ]; then
      blocked roster "$BAKE"
    elif run roster roster_check; then
      export LUNATIC_ROSTER=$ROSTER
    else
      ROSTER_FAILED="roster failed"
    fi
  fi
  : > "$RUN_DIR/roster.done"
  if want placeable; then
    if ! command -v cargo-nextest > /dev/null 2>&1; then
      skip placeable "cargo install cargo-nextest --locked" \
        "editor palette rules (no cargo-nextest)"
    elif [ -n "$ROSTER_FAILED" ] || [ ! -f "$ROSTER" ]; then
      blocked placeable \
        "${ROSTER_FAILED:-${BAKE:-no roster in this run (sh tools/check.sh roster placeable)}}"
    else
      run placeable placeable_check
    fi
  fi
}

# The interface, compiled after the bake it reads and before anything
# reads IT: tools/test-ui-*.mjs hard-fail on an unbuilt ui/bundle.json.
# Whatever stopped the bake stopped this too, so one reason carries both
# to every lane downstream (ui_built_reason).
ui_built_reason() {
  if grep -qx pack-ui-build "$FAILED"; then
    echo "pack-ui-build failed"
  else
    printf '%s\n' "$BAKE"
  fi
}
# Pack Node checks use the engine SDK, the baked art, and the served
# roster, so they wait for the roster lane: LUNATIC_PACK_WEB and
# LUNATIC_ROSTER are set only when this run produced those inputs.
ui_chain() {
  gated "$BAKE" pack-ui-build pack_ui_build_check
  until [ -f "$RUN_DIR/roster.done" ]; do sleep 1; done
  grep -qx roster "$RAN" && export LUNATIC_ROSTER=$ROSTER
  gated "$(ui_built_reason)" pack-node node "$PACK/tools/test.mjs" "$ENGINE"
}

# Content, every map, the sprite names and both chains, side by side, all
# read back out of this pack's own bake. `hints` fails a click a player
# cannot see coming.
rm -f "$RUN_DIR/roster.done"
spawn gated "$BAKE" content server test "$PACK" --load-only --web "$PACK_WEB"
spawn gated "$BAKE" hints server hints --strict "$PACK"
spawn gated "$BAKE" maps map_fixture_check
spawn gated "$BAKE" lint-assets server lint-assets "$PACK" --web "$PACK_WEB"
spawn roster_chain
spawn ui_chain
join_spawned
grep -qx roster "$RAN" && export LUNATIC_ROSTER=$ROSTER
UI_BUILT=$(ui_built_reason)

if want ui-fixture-drift && [ -n "$UI_BUILT" ]; then
  blocked ui-fixture-drift "$UI_BUILT"
else
  gated "$BAKE" ui-fixture-drift ui_fixture_drift_check
fi

gated "$BAKE" specs spec_fixture_check

if want ui-shots; then
  if [ -n "$UI_BUILT" ]; then
    blocked ui-shots "$UI_BUILT"
  else
    reason=$(ui_shot_skip)
    if [ -n "$reason" ]; then
      skip ui-shots "$reason" "pack panel pictures ($reason)"
    else
      run ui-shots ui_shots_check
    fi
  fi
fi

# From here on one lane at a time. Serial, and after the builders: several headless Chrome/SwiftShader
# instances at once flaked a pixel-diff baseline on the engine's gate.
for lane in world-pointer push-motion; do
  want "$lane" || continue
  case "$lane" in
    world-pointer) fixture=$PACK/tests/fixtures/world-pointer.json ;;
    push-motion) fixture=$PACK/tests/fixtures/push-motion.json ;;
  esac
  if [ ! -f "$fixture" ]; then
    # This pack SHIPS both fixtures; their absence is a deleted check,
    # not a pack that declares none.
    stopped "$lane" && continue
    status_line 'FAIL  %-22s %8s\n' "$lane" -
    { run_log_stamp "$lane"; echo "$fixture is missing: this pack ships it"; } > "$LOGS/$lane.log"
    lane_failed "$lane" 1
    continue
  fi
  if [ -n "$UI_BUILT" ]; then
    blocked "$lane" "$UI_BUILT"
    continue
  fi
  reason=$(live_pair_skip)
  if [ -n "$reason" ]; then
    skip "$lane" "$reason" "$lane browser check ($reason)"
  else
    case "$lane" in
      world-pointer) run world-pointer world_pointer_check ;;
      push-motion) run push-motion push_motion_check ;;
    esac
  fi
done

if want lobby-live; then
  if [ -n "$UI_BUILT" ]; then
    blocked lobby-live "$UI_BUILT"
  else
    run lobby-live node "$PACK/tools/live/lobby-live.mjs" "$ENGINE" --web "$PACK_WEB"
  fi
fi

total=$(took "$(( $(now_ms) - gate_start ))")

skipped_phrases() {
  tr '\n' ';' < "$SKIPPED" | sed 's/;$//; s/;/, /g'
}

# seal_run_log VERDICT -- what the run left unverified, then the verdict,
# into run.log (the engine's tools/gate/run-log.sh).
seal_run_log() {
  [ -s "$BLOCKED" ] && run_log_note "blocked, so unverified: $(tr '\n' ' ' < "$BLOCKED" | sed 's/ $//')"
  [ -s "$OMITTED" ] && run_log_note "omitted, so unverified: $(tr '\n' ' ' < "$OMITTED" | sed 's/ $//')"
  [ -s "$SKIPPED" ] && run_log_note "skipped, so unverified: $(skipped_phrases)"
  [ -s "$KEPT" ] && run_log_note "kept, green before on these inputs: $(tr '\n' ' ' < "$KEPT" | sed 's/ $//')"
  run_log_close "$(printf '%s' "$1" | sed 's/ *$//')" "$total"
  # A red run's green lanes are kept too: its rerun runs only the rest.
  carry_seal
}

if [ -s "$FAILED" ]; then
  if [ "$VERBOSE" != 1 ]; then
    while IFS= read -r g; do
      printf '\n===== %s =====\n' "$g"
      [ -f "$LOGS/$g.log" ] && cat "$LOGS/$g.log"
    done < "$FAILED"
  fi
  printf '\nGATE FAILED in %s: %s\n' "$total" "$(tr '\n' ' ' < "$FAILED")" >&2
  printf 'on these inputs, a rerun keeps every lane already green\n' >&2
  printf 'logs: %s\n' "$LOGS" >&2
  if [ -s "$BLOCKED" ]; then
    printf 'BLOCKED, SO UNVERIFIED: %s\n' "$(tr '\n' ' ' < "$BLOCKED")" >&2
  fi
  if [ -s "$OMITTED" ]; then
    printf 'OMITTED, SO UNVERIFIED: %s(stopped after %s failed; GATE_FAIL_FAST=0 runs them)\n' \
      "$(tr '\n' ' ' < "$OMITTED")" "$(cat "$STOP")" >&2
  fi
  if [ -s "$SKIPPED" ]; then
    printf 'SKIPPED, SO UNVERIFIED: %s\n' "$(skipped_phrases)" >&2
  fi
  seal_run_log "GATE FAILED: $(tr '\n' ' ' < "$FAILED")"
  exit 1
fi

printf 'total %-22s %8s\n' '' "$total"
printf 'logs  %s\n' "$LOGS"
# A blocked lane is unverified whichever way the run ended, so it is
# reported beside a green banner exactly as it is beside a red one.
if [ -s "$BLOCKED" ]; then
  printf 'BLOCKED, SO UNVERIFIED: %s\n' "$(tr '\n' ' ' < "$BLOCKED")" >&2
fi
# Nothing executed or was kept: every selected lane was blocked or
# skipped, or the words named no lane at all. Either way this run is
# evidence of nothing, and it says so rather than printing a banner over it.
if [ ! -s "$RAN" ] && [ ! -s "$KEPT" ]; then
  printf 'NOTHING RAN%s\n' "${ONLY:+: $ONLY matched no lane that could run}" >&2
  if [ -s "$SKIPPED" ]; then
    printf 'SKIPPED, SO UNVERIFIED: %s\n' "$(skipped_phrases)" >&2
  fi
  seal_run_log "NOTHING RAN"
  exit 1
fi
# Kept lanes are named apart from the ones this run executed.
ran_list=$(tr '\n' ' ' < "$RAN" | sed 's/ $//')
kept_list=$(tr '\n' ' ' < "$KEPT" | sed 's/ $//')
if [ -n "$ONLY" ]; then
  banner="SELECTED PACK GATES GREEN: $ran_list"
  [ -n "$kept_list" ] && banner="$banner${ran_list:+; }kept: $kept_list"
else
  banner="ALL PACK GATES GREEN"
  [ -n "$kept_list" ] && banner="$banner ($(wc -l < "$KEPT" | tr -d ' ') kept, green before on these inputs)"
fi
echo "$banner"
if [ -s "$SKIPPED" ]; then
  echo "SKIPPED, SO UNVERIFIED: $(skipped_phrases)"
fi
seal_run_log "$banner"
