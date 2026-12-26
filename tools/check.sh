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
# THE FULL RUN IS THE LANDER'S. A run selecting every lane (none named,
# or selectors that match them all) refuses (exit 2) unless GATE_LANDING=1
# (or CI / GATE_PROBE is set); a builder names lanes. GATE_FAIL_FAST
# (default 1, including under GATE_LANDING=1; explicit `stages` reports every
# lane in the current stage before stopping; explicit 0 runs every stage):
# under 1, after the first FAIL no lane starts and, on Linux, every lane in
# flight has its process tree stopped; under `stages`, every lane in the
# current stage reports, then later stages (Phase 2 or ui-shots/live) are
# omitted. Omitted lanes read `omit` and the verdict names them
# OMITTED, SO UNVERIFIED (the engine's docs/gates.md). Elsewhere a lane in
# flight finishes, and specs stop taking new files (`test --fail-fast`). An
# interrupted run stops every lane's process tree before releasing locks.
#
# CONCURRENT LANES. The eight pre-build lints run beside build and bake;
# once bake and pack-ui-build finish, content, hints, maps, lint-assets,
# roster then placeable, pack-node, ui-fixture-drift (serialized by
# target/ui-fixture.lock) and specs run side by side, each spawned
# command writing its own bookkeeping files, merged when it is joined.
# After ui-shots, GATE_LIVE_JOBS bounds the functional browser lanes.
# Timing-sensitive push-motion runs alone last.
# VERBOSE=1 runs all of it one at a time, so the streamed output stays
# readable. Once `build` passed, lanes invoke the built engine binaries directly.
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
PACK_LANES="luau luau-idioms middle-pin lint-units tree-shape terms doc-budget engine-revision build bake content hints maps lint-assets roster placeable pack-ui-build pack-node ui-fixture-drift specs ui-shots world-pointer push-motion lobby-live staff-round-live storage-live perspectives-live"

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

# A full run is the lander's: one per landing batch on the merged tip,
# however its selection is spelled (`sh tools/check.sh e` selects every
# lane too). Builders name the lanes their change touches.
SELECTS_ALL=1
for lane in $PACK_LANES; do
  want "$lane" || { SELECTS_ALL=0; break; }
done
SELECTION=${ONLY:-all lanes}
[ "$SELECTS_ALL" = 1 ] && SELECTION="all lanes"
if [ "$SELECTS_ALL" = 1 ] && [ "${GATE_LANDING:-0}" != 1 ] && [ -z "${GATE_PROBE:-}" ] &&
  [ -z "${CI:-}" ]; then
  {
    [ -z "$ONLY" ] || echo "'$ONLY' selects every lane"
    echo "a full pack gate is the lander's: GATE_LANDING=1 sh tools/check.sh"
    echo "  while building, run only the lanes your change touches: sh tools/check.sh <lane>..."
    echo "  lanes: $PACK_LANES"
    echo "  strict Luau: node \"\$LUNATIC_ENGINE/tools/luau.mjs\" check \"\$PWD\""
    echo "  focused specs by name: README.md §Specs"
  } >&2
  exit 2
fi
# An explicit GATE_FAIL_FAST wins; default is 1 even under GATE_LANDING=1 so
# a failure stops sibling work immediately (`stages` reports siblings in each
# stage before stopping at stage boundaries; `0` runs every stage).
if [ -z "${GATE_FAIL_FAST:-}" ]; then
  GATE_FAIL_FAST=1
fi

# Auto-link the primary engine checkout's pack-ui/node_modules inside a fresh
# engine worktree when its lockfile matches, before the missing-tooling check.
if [ -f "$ENGINE/tools/gate/ensure-pack-ui-deps.sh" ]; then
  . "$ENGINE/tools/gate/ensure-pack-ui-deps.sh"
  ensure_pack_ui_deps "$ENGINE"
fi

# Node tests and the lint of native shot artifacts use the engine's esbuild.
if { want pack-node || want ui-shots; } && [ ! -d "$ENGINE/pack-ui/node_modules" ]; then
  echo "$ENGINE/pack-ui/node_modules is missing: the engine's node tooling is not installed" >&2
  echo "  npm --prefix \"$ENGINE/pack-ui\" ci" >&2
  exit 1
fi
# This pack's served document root: the whole bake, inside this
# repository, never the engine's. Read back by every headless
# subcommand and by the live browser runners as `--web`. Overridable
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
# (crates/lunatic-editor-ui/tests/placeable.rs) and by the pack's own node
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

# Lanes in flight can be stopped where their process trees can be listed:
# Linux, as the engine's tools/gate/bookkeeping.sh (`gate_kill_tree`).
STOPS_INFLIGHT=0
if [ "$(uname -s 2>/dev/null)" = Linux ] && ps -eo pid=,ppid= > /dev/null 2>&1; then
  STOPS_INFLIGHT=1
fi
# tree_pids ROOT... -- every ROOT and all its descendants from one `ps`
# snapshot, deduplicated and never naming the driver itself.
tree_pids() {
  [ "$#" -gt 0 ] || return 0
  ps -eo pid=,ppid= 2>/dev/null | awk -v roots="$*" -v self="$$" '
    { kids[$2] = kids[$2] " " $1 }
    END {
      queue = roots
      while (queue != "") {
        n = split(queue, at, " "); queue = ""
        for (i = 1; i <= n; i++) {
          if (at[i] != "" && at[i] != self && !(at[i] in seen)) {
            seen[at[i]] = 1
            out = out " " at[i]
            queue = queue kids[at[i]]
          }
        }
      }
      print out
    }'
}

# live_pids PID... -- non-zombie live PIDs among the arguments.
live_pids() {
  [ "$#" -gt 0 ] || return 0
  ps -eo pid=,stat= 2>/dev/null | awk -v list="$*" '
    BEGIN { n = split(list, a); for (i = 1; i <= n; i++) want[a[i]] = 1 }
    ($1 in want) && substr($2, 1, 1) != "Z" { print $1 }
  '
}

# kill_tree PID... -- TERM each PID and every descendant, from one `ps`
# snapshot; TREE_PIDS names them all.
kill_tree() {
  TREE_PIDS=$(tree_pids "$@")
  [ -n "$(printf '%s' "$TREE_PIDS" | tr -d ' \n')" ] || return 0
  kill -TERM $TREE_PIDS 2>/dev/null
  return 0
}

# kill_tree_wait PID... -- TERM each PID and every descendant, poll up to 5 s
# for exit, then escalate surviving descendants to KILL and wait until dead.
kill_tree_wait() {
  [ "$#" -gt 0 ] || return 0
  kill_tree "$@"
  [ -n "$(printf '%s' "$TREE_PIDS" | tr -d ' \n')" ] || return 0
  kt_tries=0
  while [ "$kt_tries" -lt 50 ]; do
    kt_live=$(live_pids $TREE_PIDS)
    [ -n "$kt_live" ] || return 0
    sleep 0.1
    kt_tries=$((kt_tries + 1))
  done
  kt_live=$(live_pids $TREE_PIDS)
  if [ -n "$kt_live" ]; then
    kt_kill=$(tree_pids $kt_live)
    [ -n "$(printf '%s' "$kt_kill" | tr -d ' \n')" ] || kt_kill=$kt_live
    kill -KILL $kt_kill 2>/dev/null
    kt_tries=0
    while [ "$kt_tries" -lt 50 ]; do
      kt_still=$(live_pids $kt_kill)
      [ -n "$kt_still" ] || break
      sleep 0.1
      kt_tries=$((kt_tries + 1))
    done
  fi
  return 0
}

read_lock_owner() {
  lock_pid= lock_started= lock_lanes=
  [ -f "$LOCK/owner" ] || return 1
  { read -r lock_pid; read -r lock_started; read -r lock_lanes; } < "$LOCK/owner"
  [ -n "$lock_pid" ]
}

take_lock() {
  mkdir "$LOCK" 2>/dev/null || return 1
  printf '%s\n%s\n%s\n' "$$" "$(date '+%Y-%m-%d %H:%M:%S')" "$SELECTION" \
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
# Source-only pre-build lints that read no CARRY_PRODUCERS output and seal on
# held inputs even when producers were omitted ($ENGINE/tools/gate/carry.sh).
CARRY_INDEPENDENT="luau luau-idioms middle-pin lint-units tree-shape terms doc-budget engine-revision"
# Browser-driven lanes whose carry ledger adds browser versions and browser env vars.
CARRY_BROWSER_GATES="world-pointer push-motion lobby-live staff-round-live storage-live perspectives-live"
# What these lanes run against beyond this pack's own tree: the engine's
# checkout and compiled GUI web bundle, plus its pack-ui install and toolchain.
# An unknown engine tree keeps nothing.
pack_carry_independent_inputs() {
  (cd "$ENGINE" && prov_snapshot && carry_checkout engine) &&
    carry_files 'engine pack-ui/node_modules' "$ENGINE/pack-ui/node_modules/.package-lock.json"
}
pack_carry_dependent_inputs() {
  carry_files 'engine target/gui-web' "$ENGINE/target/gui-web"
}
pack_carry_inputs() {
  pack_carry_independent_inputs && pack_carry_dependent_inputs
}
CARRY_EXTRA=pack_carry_inputs
CARRY_EXTRA_INDEPENDENT=pack_carry_independent_inputs
CARRY_EXTRA_DEPENDENT=pack_carry_dependent_inputs
CARRY_TOOLCHAIN_DIR=$ENGINE
if [ -f "$ENGINE/tools/gate/carry.sh" ]; then
  . "$ENGINE/tools/gate/carry.sh"
else
  carry_open() { KEPT=$RUN_DIR/kept; : > "$KEPT"; run_log_note "kept gates: none ($ENGINE has no tools/gate/carry.sh)"; }
  carry_kept() { return 1; }
  carry_green() { :; }
  carry_seal() { :; }
fi
# spawn COMMAND... -- run it in the background (inline under VERBOSE=1),
# its pid in SPAWN_PID. A spawned command reports through bookkeeping
# files of its own (spawn.N/), never its exit status or variables, and
# writes spawn.N/done once COMMAND returns.
SPAWNED=
# Only numeric ids go in word lists. RUN_DIR can contain spaces.
SPAWN_IDS=
SPAWN_PID=
SPAWN_COUNT=0
spawn() {
  SPAWN_PID=
  if [ "$VERBOSE" = 1 ]; then
    "$@"
    return 0
  fi
  SPAWN_COUNT=$((SPAWN_COUNT + 1))
  sp_dir=$RUN_DIR/spawn.$SPAWN_COUNT
  mkdir -p "$sp_dir"
  case $1 in
    run | live_lane_run) printf '%s\n' "$2" ;;
    gated) printf '%s\n' "$3" ;;
    *) printf '%s\n' "$1" ;;
  esac > "$sp_dir/label"
  (
    trap - EXIT INT TERM
    LOCK_HELD=0 MACHINE_LOCK_HELD=0
    FAILED=$sp_dir/failed BLOCKED=$sp_dir/blocked OMITTED=$sp_dir/omitted
    RAN=$sp_dir/ran SKIPPED=$sp_dir/skipped KEPT=$sp_dir/kept
    CARRY_GREEN=$sp_dir/green RUN_LOG=$sp_dir/run.log
    for sp_file in "$FAILED" "$BLOCKED" "$OMITTED" "$RAN" "$SKIPPED" "$KEPT"; do
      : > "$sp_file"
    done
    "$@"
    : > "$sp_dir/done"
  ) &
  SPAWN_PID=$!
  SPAWNED="$SPAWNED $SPAWN_PID"
  SPAWN_IDS="$SPAWN_IDS $SPAWN_COUNT"
}
# merge_spawned -- every spawned command's bookkeeping, appended to this
# run's own files in spawn order.
merge_spawned() {
  for ms_id in $SPAWN_IDS; do
    ms_dir=$RUN_DIR/spawn.$ms_id
    for ms_pair in "run.log:$RUN_LOG" "failed:$FAILED" "blocked:$BLOCKED" \
      "omitted:$OMITTED" "ran:$RAN" "skipped:$SKIPPED" "kept:${KEPT:-}" \
      "green:${CARRY_GREEN:-}"; do
      ms_to=${ms_pair#*:}
      [ -n "$ms_to" ] && [ -s "$ms_dir/${ms_pair%%:*}" ] || continue
      cat "$ms_dir/${ms_pair%%:*}" >> "$ms_to"
    done
  done
  SPAWN_IDS=
}
# join_spawned -- wait for every spawned command and merge its files. One
# that exited without its done marker (killed, or `exit` in a lane
# function) FAILs as spawned-LABEL: its lanes may never have reported.
join_spawned() {
  if [ -n "$SPAWNED" ]; then
    set -- $SPAWNED
    SPAWNED=$*
    while [ "$#" -gt 0 ]; do
      pid=$1
      shift
      wait "$pid"
      SPAWNED=$*
    done
  fi
  js_ids=$SPAWN_IDS
  merge_spawned
  for js_id in $js_ids; do
    js_dir=$RUN_DIR/spawn.$js_id
    [ -f "$js_dir/done" ] && continue
    js_name=spawned-$(cat "$js_dir/label")
    status_line 'FAIL  %-22s %8s  (exited before it finished reporting)\n' "$js_name" -
    {
      run_log_stamp "$js_name"
      echo "the spawned command for $(cat "$js_dir/label") exited without its done marker:"
      echo "killed, or an \`exit\` in a lane function; its status lines above are all it reported"
    } > "$LOGS/$js_name.log"
    lane_failed "$js_name" 1
  done
}
# spawn_stop -- an interrupted run stops what it spawned and every lane in
# flight. On Linux it TERMs their whole process trees, waits up to 5 s, and
# escalates any survivors to KILL until dead so nothing outlives the locks;
# elsewhere it TERMs the spawned subshells only.
spawn_stop() {
  if [ "$STOPS_INFLIGHT" != 1 ]; then
    [ -z "$SPAWNED" ] || kill $SPAWNED 2>/dev/null
    return 0
  fi
  ss_roots=$SPAWNED
  for ss_file in "${RUN_DIR:-/nonexistent}"/inflight.*; do
    [ -f "$ss_file" ] && ss_roots="$ss_roots $(cat "$ss_file" 2>/dev/null)"
  done
  [ -n "$(printf '%s' "$ss_roots" | tr -d ' \n')" ] || return 0
  kill_tree_wait $ss_roots
  for ss_pid in $ss_roots; do wait "$ss_pid" 2>/dev/null; done
  return 0
}
# prune_deferred_carry -- pack-node defers initial-tree layout lint to ui-shots
# on runs that select both; do not seal pack-node into the carry ledger unless
# ui-shots passed (or was kept green) in this run.
prune_deferred_carry() {
  [ -n "${RUN_DIR:-}" ] && [ -f "$RUN_DIR/pack-node-deferred" ] || return 0
  [ -s "${CARRY_GREEN:-}" ] || return 0
  if grep -qx ui-shots "${RAN:-/dev/null}" 2>/dev/null ||
    grep -qx ui-shots "${KEPT:-/dev/null}" 2>/dev/null; then
    return 0
  fi
  awk '$2 != "pack-node"' "$CARRY_GREEN" > "$CARRY_GREEN.tmp" && mv "$CARRY_GREEN.tmp" "$CARRY_GREEN"
}
pack_interrupt() {
  trap '' INT TERM
  spawn_stop
  merge_spawned
  run_log_interrupted "$1"
  command -v machine_lock_release > /dev/null 2>&1 && machine_lock_release
  prune_deferred_carry
  carry_seal
  release_lock
  exit "$2"
}
trap release_lock EXIT
trap 'pack_interrupt SIGINT 130' INT
trap 'pack_interrupt SIGTERM 143' TERM

# See ONE PER MACHINE above. An engine older than the lock has none to
# take; the run says so and goes ahead, since the lock guards the box's
# load, not what any lane proves.
if [ -f "$ENGINE/tools/gate/machine-lock.sh" ]; then
  . "$ENGINE/tools/gate/machine-lock.sh"
  trap 'machine_lock_release; release_lock' EXIT
  machine_lock_acquire "pack gate in $PACK (engine $ENGINE): $SELECTION"
  gate_full_width
else
  echo "note  $ENGINE has no tools/gate/machine-lock.sh: no machine gate lock taken"
fi

# See THE LOG FOLDER above. Taken once the machine lock is held, so a
# queued run records the tree it actually checks, not the one it queued
# on. It sets LOGS and RUN_LOG.
run_log_open "$SELECTION"

# The verdict counts THIS run's failures out of THIS run's files, so
# nothing reaching into a shared $GATE can turn a red run green by
# truncating a file it shares.
RUN_DIR=$GATE/run.$$
FAILED=$RUN_DIR/failed
INCONCLUSIVE=$RUN_DIR/inconclusive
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
: > "$INCONCLUSIVE"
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
  run_skipped=$SKIPPED
  SKIPPED=$RUN_DIR/skipped.$name
  : > "$SKIPPED"
  rm -f "$RUN_DIR/lane-skip.$name"
  if [ "$VERBOSE" = 1 ]; then
    printf '\n== %s ==\n' "$name"
    run_exec "$name" "$@"
    rc=$?
  else
    { run_log_stamp "$name"; run_exec "$name" "$@"; } > "$LOGS/$name.log" 2>&1
    rc=$?
  fi
  SKIPPED=$run_skipped
  elapsed=$(took "$(( $(now_ms) - start ))")
  # Stopped in flight (or failing once stopped): unverified, never red.
  if [ "$rc" -ne 0 ] && [ "$STOPS_INFLIGHT" = 1 ] && [ -f "$STOP" ]; then
    omit "$name" "$elapsed"
    return "$rc"
  fi
  cat "$RUN_DIR/skipped.$name" >> "$SKIPPED"
  if [ "$rc" -eq 0 ] && [ -f "$RUN_DIR/lane-skip.$name" ]; then
    status_line 'skip  %-22s %8s  (%s)\n' "$name" "$elapsed" \
      "$(cat "$RUN_DIR/lane-skip.$name")"
  elif [ "$rc" -eq 0 ]; then
    status_line 'ok    %-22s %8s\n' "$name" "$elapsed"
    printf '%s\n' "$name" >> "$RAN"
    carry_green "$name" "$RUN_DIR/skipped.$name"
  elif [ "$name" = push-motion ] && [ "$rc" -eq 75 ]; then
    # The serial browser lane could not measure. Never carry it as green.
    status_line 'INCONCLUSIVE %-22s %8s  (see its log)\n' "$name" "$elapsed"
    printf '%s\n' "$name" >> "$INCONCLUSIVE"
  else
    status_line 'FAIL  %-22s %8s\n' "$name" "$elapsed"
    lane_failed "$name" "$rc"
  fi
  return "$rc"
}

# run_exec NAME COMMAND... -- the lane's own command. Where lanes in
# flight can be stopped it runs as a child registered in inflight.NAME,
# for lane_failed and an interrupt to stop.
run_exec() {
  re_name=$1
  shift
  if [ "$STOPS_INFLIGHT" != 1 ]; then
    "$@"
    return
  fi
  "$@" &
  re_pid=$!
  printf '%s\n' "$re_pid" > "$RUN_DIR/inflight.$re_name"
  # A stop written between run's check and the registration above.
  [ -f "$STOP" ] && kill_tree_wait "$re_pid"
  wait "$re_pid"
  re_rc=$?
  rm -f "$RUN_DIR/inflight.$re_name"
  return "$re_rc"
}

# lane_failed NAME RC -- NAME is red. Under fail fast the first failure
# (never an inconclusive 75) writes `stop`; `mkdir` claims it atomically
# and the rename publishes it whole. Then every lane in flight has its
# process tree stopped where that is possible (STOPS_INFLIGHT).
lane_failed() {
  printf '%s\n' "$1" >> "$FAILED"
  [ "$GATE_FAIL_FAST" = 1 ] && [ "$2" != 75 ] || return 0
  mkdir "$STOP.claim" 2>/dev/null || return 0
  printf '%s\n' "$1" > "$STOP.new" && mv "$STOP.new" "$STOP"
  [ "$STOPS_INFLIGHT" = 1 ] || return 0
  lf_pids=
  for lf_file in "$RUN_DIR"/inflight.*; do
    [ -f "$lf_file" ] || continue
    lf_pid=$(cat "$lf_file" 2>/dev/null)
    [ -z "$lf_pid" ] || lf_pids="$lf_pids $lf_pid"
  done
  [ -n "$(printf '%s' "$lf_pids" | tr -d ' \n')" ] || return 0
  kill_tree_wait $lf_pids
  return 0
}

# stage_stop_if_failed -- under GATE_FAIL_FAST=stages, every failure in the
# finished stage has reported; write STOP so later stages omit cleanly.
stage_stop_if_failed() {
  [ "$GATE_FAIL_FAST" = stages ] && [ -s "$FAILED" ] && [ ! -f "$STOP" ] || return 0
  mkdir "$STOP.claim" 2>/dev/null || return 0
  head -n 1 "$FAILED" > "$STOP.new" && mv "$STOP.new" "$STOP"
}

# omit NAME ELAPSED -- fail fast stopped this run before NAME reached a
# verdict: it is unverified, never red.
omit() {
  status_line 'omit  %-22s %8s  (stopped after %s failed)\n' "$1" "$2" "$(cat "$STOP")"
  printf '%s\n' "$1" >> "$OMITTED"
}

# stopped NAME -- true, with an `omit` line, once fail fast stopped this
# run: NAME is not started.
stopped() {
  [ -f "$STOP" ] || return 1
  omit "$1" -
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
# The engine binaries every lane runs, built in ONE selection matching the
# engine gate's `NATIVE_SELECT` (tools/gate/lane-native.sh): cargo unifies
# dependency features across it, so a narrower `-p` set compiles a second copy
# of lunatic-sim/lunatic-server/xtask right after an engine gate. The server
# and the xtask its specs run UI gestures in (`xtask spec-ui`) share one build,
# never an older xtask beside a newer server.
if grep -q '^libtest-helper' "$ENGINE/crates/lunatic-ui-guest/Cargo.toml" 2>/dev/null; then
  ENGINE_PACKAGES="--workspace --exclude lunatic-gui --features lunatic-ui-guest/libtest-helper --bin lunatic-server --bin lunatic-gateway --bin xtask"
else
  ENGINE_PACKAGES="-p lunatic-server -p lunatic-gateway -p xtask"
fi
ENGINE_BUILT=0
# engine_built -- true once THIS run's `build` passed; otherwise it builds
# that selection now (a no-op when fresh), so a filtered run never reads
# a stale binary.
engine_built() {
  [ "$ENGINE_BUILT" = 1 ] ||
    engine_cargo build -q --manifest-path "$ENGINE/Cargo.toml" $ENGINE_PACKAGES
}
# engine_target -- ENGINE_TARGET, the engine's target directory as cargo
# resolves it from its environment and configuration (`cargo metadata`),
# read once in the main shell before any lane runs a binary.
ENGINE_TARGET=
engine_target() {
  [ -z "$ENGINE_TARGET" ] || return 0
  ENGINE_TARGET=$(engine_cargo metadata --no-deps --format-version 1 | node -e '
    let s = "";
    process.stdin.on("data", (d) => (s += d)).on("end", () =>
      process.stdout.write(JSON.parse(s).target_directory ?? ""));') || ENGINE_TARGET=
  [ -n "$ENGINE_TARGET" ] && return 0
  echo "cargo metadata named no target directory for $ENGINE" >&2
  return 1
}
# engine_bin NAME -- the path of the built binary NAME.
engine_bin() {
  engine_target || return 1
  eb_bin=$ENGINE_TARGET/${CARGO_BUILD_TARGET:+$CARGO_BUILD_TARGET/}debug/$1
  [ -f "$eb_bin.exe" ] && eb_bin=$eb_bin.exe
  printf '%s\n' "$eb_bin"
}
# The binaries invoked directly from the engine checkout, as `cargo run`
# would: concurrent lanes never wait on cargo's target-directory lock.
server() {
  engine_built || return $?
  sv_bin=$(engine_bin lunatic-server) || return 1
  (cd "$ENGINE" && "$sv_bin" "$@")
}
xtask() {
  engine_built || return $?
  xt_bin=$(engine_bin xtask) || return 1
  (cd "$ENGINE" && "$xt_bin" "$@")
}
# The headless UI shot binary shares the engine's GUI target dir (`target/gate/gui`)
# so it reuses GPUI crates and never contends on `$ENGINE/target/.cargo-lock`
# with `build` or `placeable`. Built once in `build_check` on full runs, or on
# demand in filtered runs, and invoked directly.
UI_SHOT_BUILT=0
ui_shot_needs_build() {
  [ -z "$(ui_shot_skip)" ] || return 1
  { want ui-shots || want ui-fixture-drift; } && return 0
  want pack-node && ! want ui-shots
}
ui_shot_target() {
  engine_target || return 1
  ENGINE_GUI_TARGET=${ENGINE_GUI_TARGET:-$ENGINE_TARGET/gate/gui}
}
ui_shot_built() {
  [ "$UI_SHOT_BUILT" = 1 ] && return 0
  ui_shot_target || return 1
  (cd "$ENGINE" && CARGO_TARGET_DIR="$ENGINE_GUI_TARGET" cargo build -q \
    --manifest-path "$ENGINE/Cargo.toml" -p lunatic-gui --features shots --bin ui_shot)
}
ui_shot_bin() {
  ui_shot_target || return 1
  us_bin=$ENGINE_GUI_TARGET/${CARGO_BUILD_TARGET:+$CARGO_BUILD_TARGET/}debug/ui_shot
  [ -f "$us_bin.exe" ] && us_bin=$us_bin.exe
  printf '%s\n' "$us_bin"
}
ui_shot_exec() {
  ui_shot_built || return $?
  us_bin=$(ui_shot_bin) || return 1
  (cd "$ENGINE" && "$us_bin" "$@")
}

# ---------------------------------------------------------------- lanes

# Strict Luau over every trusted source this pack ships (AGENTS.md,
# "Content design rules"): the one check that needs no build at all.
lane_luau() {
  run luau node "$ENGINE/tools/luau.mjs" check "$PACK"
}

# The two Luau rules a pattern can see, over content/ and tests/
# (docs/LUAU-DIALECT.md "Idioms and cost"). A `--!` comment: strict mode
# is .luaurc's and the compiler level is the engine's, so a file sets
# neither. A library function cached in a local: nothing fastcalls in
# the engine's VM, so the cache saves nothing and hides the callee.
luau_idioms_check() {
  rc=0
  hot=$(grep -rnE --include='*.luau' -e '^[[:space:]]*--!' content tests)
  [ $? -le 1 ] || return 2
  cached=$(grep -rnE --include='*.luau' \
    -e '^[[:space:]]*local [A-Za-z_][A-Za-z0-9_, ]*(:[^=]*)? = (math|string|table|bit32|buffer|utf8)\.[a-z0-9_]+[[:space:]]*([;,].*|--.*)?$' \
    content tests)
  [ $? -le 1 ] || return 2
  cached=$(printf '%s\n' "$cached" | grep -vE '= (math\.(huge|pi)|utf8\.charpattern)[[:space:]]*([;,].*|--.*)?$')
  if [ -n "$hot" ]; then
    printf '%s\n' "$hot" >&2
    echo "luau-idioms: remove the --! comment; no trusted file carries one" >&2
    rc=1
  fi
  if [ -n "$cached" ]; then
    printf '%s\n' "$cached" >&2
    echo "luau-idioms: call the library function directly (math.floor(x)), or use the operator (a // b)" >&2
    rc=1
  fi
  return $rc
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
  if xtask build-ui --pack "$PACK" --web "$PACK_WEB"; then
    return 0
  fi
  # A stale bundle from an earlier green build must not let UI-pressing
  # specs pass against code that no longer compiles.
  rm -f "$PACK/ui/bundle.json" "$PACK/ui/staff.json"
  return 1
}

# The binaries the live browser runners launch with `--no-build`, and
# the baker every content lane goes through. When UI shots are wanted on Linux,
# `ui_shot` builds alongside them in its own target dir (`target/gate/gui`).
build_check() {
  if ui_shot_needs_build; then
    ui_shot_target || return 1
    engine_cargo build -q --manifest-path "$ENGINE/Cargo.toml" $ENGINE_PACKAGES &
    bc_eng=$!
    (cd "$ENGINE" && CARGO_TARGET_DIR="$ENGINE_GUI_TARGET" cargo build -q \
      --manifest-path "$ENGINE/Cargo.toml" -p lunatic-gui --features shots --bin ui_shot) &
    bc_shot=$!
    bc_rc=0
    wait "$bc_eng" || bc_rc=$?
    wait "$bc_shot" || bc_rc=$?
    return "$bc_rc"
  fi
  engine_cargo build -q --manifest-path "$ENGINE/Cargo.toml" $ENGINE_PACKAGES
}

# Keep the editor roster separate from the explicitly public projection.
# Run the same release command an author runs against this bake.
roster_check() {
  server roster "$PACK" --web "$PACK_WEB" > "$ROSTER" || return 1
  wiki_server=$(engine_bin lunatic-server) || return 1
  wiki_output=$(cd "$GATE" && pwd)/wiki.json || return 1
  xtask build-wiki --server "$wiki_server" --pack "$PACK" --web "$PACK_WEB" \
    --out "$wiki_output" || return 1
  node tools/check-wiki.mjs "$wiki_output"
}

# Is what this pack declares actually offered in the map editor? The
# server dumps the roster it would serve and the engine's `placeable`
# test builds the palette and checks art against this pack's bake
# (`LUNATIC_WEB_ROOT`).
#
# Workspace selection lives in `$ENGINE/tools/gate/placeable.sh`
# (`placeable_nextest`), which excludes `lunatic-gui`
# (the engine's docs/gates/gui-lane.md).
placeable_check() {
  placeable_nextest LUNATIC_ROSTER="$ROSTER" LUNATIC_WEB_ROOT="$PACK_WEB"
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
# spec_takes FLAG -- whether that engine's `test` subcommand parses FLAG,
# read from the file that parses its arguments.
spec_takes() {
  grep -qF -- "\"$1\"" "$ENGINE/crates/lunatic-server/src/server_subcommands.rs" 2>/dev/null
}
# seed_spec_order TARGET -- in a fresh git worktree with no local spec timing
# hint yet, seed it from the primary checkout's target/gate/spec-order.json.
# Purely a scheduling hint (slowest first); never affects which specs run.
seed_spec_order() {
  [ -f "$1" ] && return 0
  so_common=$(git -C "$PACK" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
  case $so_common in
    */.git) so_primary=${so_common%/.git} ;;
    *) return 0 ;;
  esac
  [ "$so_primary" != "$PACK" ] || return 0
  so_src=$so_primary/target/gate/spec-order.json
  [ -f "$so_src" ] && cp "$so_src" "$1" 2>/dev/null || true
}
spec_fixture_check() {
  report=$GATE/spec-results.json
  order=$GATE/spec-order.json
  rm -f "$report"
  seed_spec_order "$order"
  set -- --web "$PACK_WEB" --json "$report"
  if spec_takes --order-by && [ -f "$order" ]; then
    set -- "$@" --order-by "$order"
  fi
  if [ "$GATE_FAIL_FAST" = 1 ] && [ -z "$UI_BUILT" ] && spec_takes --fail-fast; then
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
  rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  . "$PACK/tests/fixtures/devil-hands/specs.sh" || return $?
  devil_hands_fixture_check
}

# ---------------------------------------------------- browser lanes

browser_skip() {
  bs_module=$ENGINE/tools/ui-lab/cdp.mjs
  if command -v cygpath >/dev/null 2>&1; then bs_module=$(cygpath -am "$bs_module"); fi
  node --input-type=module -e '
    import { pathToFileURL } from "node:url";
    const { findChrome } = await import(pathToFileURL(process.argv[1]));
    process.exit(await findChrome() ? 0 : 1);
  ' "$bs_module" \
    || { echo "no Chromium (set CHROME)"; return; }
}

# The live pair serves this pack's bake through the ENGINE's compiled GUI
# web bundle, so its wasm module and entrypoint must exist.
live_pair_skip() {
  [ -f "$ENGINE/target/gui-web/gui_bg.wasm" ] \
    || { echo "no compiled GUI client (sh $ENGINE/tools/build-gui-web.sh)"; return; }
  [ -f "$ENGINE/target/gui-web/index.html" ] \
    || { echo "no GUI web entrypoint (sh $ENGINE/tools/build-gui-web.sh)"; return; }
  [ -f "$ENGINE/target/gui-web/protocol-stamp.json" ] \
    || { echo "no stamped GUI client (sh $ENGINE/tools/build-gui-web.sh)"; return; }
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
  env PUSH_MOTION_REQUIRE_GPU=1 \
    PUSH_MOTION_OUTPUT="$GATE/push-motion-live" \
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

# ui_shot_trees FIXTURES OUT [ARGS...] -- dump initial guest trees without a GPU
# adapter so pack layout lint runs even on headless GPU-less hosts.
ui_shot_trees() {
  fixtures=$1
  out=$2
  shift 2
  rm -f "$out.out"
  ui_shot_exec "$fixtures" --out "$out" --pack "$PACK" --web "$PACK_WEB" "$@" \
    --trees-only > "$out.out" 2>&1
  rc=$?
  cat "$out.out"
  return "$rc"
}

# Dump and lint initial guest trees for one audience with no GPU. A green
# run stamps $RUN_DIR so a later lane in the same gate (the ui-shots no-GPU
# fallback after pack-node already linted) does not dump and lint twice.
ui_layout_lint_audience() {
  audience=$1
  fixtures=$2
  out=$3
  shift 3
  stamp=$RUN_DIR/ui-layout-lint-$audience.ok
  [ -f "$stamp" ] && return 0
  rm -rf "$out"
  rm -f "$out.out"
  ui_shot_trees "$fixtures" "$out" "$@" || return $?
  LUNATIC_ENGINE="$ENGINE" node "$PACK/tools/test-ui-fixtures.mjs" \
    --initial-trees "$out" --audience "$audience" || return $?
  touch "$stamp"
}

ui_layout_lint_check() {
  ui_layout_lint_audience ordinary "$PACK/ui/fixtures" "$GATE/ui-trees" || return $?
  if [ -d "$PACK/ui/staff/fixtures" ]; then
    ui_layout_lint_audience staff "$PACK/ui/staff/fixtures" "$GATE/ui-trees-staff" --audience staff || return $?
  fi
}

pack_node_check() {
  node "$PACK/tools/test.mjs" "$ENGINE" || return $?
  if want ui-shots; then
    [ -z "${RUN_DIR:-}" ] || : > "$RUN_DIR/pack-node-deferred"
    echo "pack-node: initial-tree UI layout lint deferred to ui-shots"
    return 0
  fi
  skip=$(ui_shot_skip)
  if [ -z "$skip" ]; then
    ui_layout_lint_check || return $?
  else
    printf '%s\n' "initial-tree UI layout lint ($skip)" >> "$SKIPPED"
  fi
}

# Every disclosed-view fixture this pack ships, drawn windowless by the
# engine's ui_shot through the real coordinator and guests: a guest fault,
# failed step expectation, geometry difference, contact/OOC overlap, or missing,
# half or orphaned baseline fails the lane. Exit 3 is the tool's no-adapter code
# (the engine's docs/pack-ui/windowless-shots.md): the lane reads `skip`,
# never `ok`, while still running GPU-free initial-tree layout lint.
# After each audience draw, test-ui-fixtures lints the saved initial package
# trees against their bundles; the required primary is nonempty, an addon may be null.
ui_shots_check() {
  rm -rf "$GATE/ui-shots" "$GATE/ui-shots-staff"
  rm -f "$GATE/ui-shots-staff.out"
  ui_shot_pass "$PACK/ui/fixtures" "$GATE/ui-shots"
  rc=$?
  if [ "$rc" -eq 3 ]; then
    ui_layout_lint_check || return $?
    return 0
  fi
  [ "$rc" -eq 0 ] || return "$rc"
  LUNATIC_ENGINE="$ENGINE" node "$PACK/tools/test-ui-fixtures.mjs" \
    --initial-trees "$GATE/ui-shots" --audience ordinary || return $?
  if [ -d "$PACK/ui/staff/fixtures" ]; then
    ui_shot_pass "$PACK/ui/staff/fixtures" "$GATE/ui-shots-staff" --audience staff
    rc=$?
    if [ "$rc" -eq 3 ]; then
      ui_layout_lint_check || return $?
      return 0
    fi
    [ "$rc" -eq 0 ] || return "$rc"
    LUNATIC_ENGINE="$ENGINE" node "$PACK/tools/test-ui-fixtures.mjs" \
      --initial-trees "$GATE/ui-shots-staff" --audience staff || return $?
  fi
  node "$PACK/tools/ui-geometry-check.mjs" "$GATE/ui-shots"
}

# ui_shot_takes FLAG -- whether that engine's ui_shot parses FLAG.
ui_shot_takes() {
  grep -qF -- "\"$1\"" "$ENGINE/crates/lunatic-gui/src/bin/ui_shot.rs" 2>/dev/null
}

# ui_shot_pass FIXTURES OUT [ARGS...] -- one ui_shot check, its output
# kept beside OUT and echoed into the lane log. Exit 3 declares the whole
# lane skipped and returns 3 for the caller to stop.
ui_shot_pass() {
  fixtures=$1
  out=$2
  shift 2
  rm -f "$out.out"
  no_png=
  ui_shot_takes --no-png && no_png=--no-png
  ui_shot_exec "$fixtures" --out "$out" --pack "$PACK" --web "$PACK_WEB" "$@" \
    --check $no_png > "$out.out" 2>&1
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
  drift_server=$(engine_bin lunatic-server) || return 1
  xtask ui-fixture "$PACK" --manifest --check \
    --out-dir "$PACK/ui/fixture-cases/generated" --web "$PACK_WEB" \
    --server "$drift_server" || return $?
  rm -rf "$GATE/ui-fixture-drift-shots"
  no_png=
  ui_shot_takes --no-png && no_png=--no-png
  ui_shot_exec "$PACK/ui/fixture-cases/generated" --out "$GATE/ui-fixture-drift-shots" \
    --pack "$PACK" --web "$PACK_WEB" --check $no_png --allow-missing-baselines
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
spawn run luau-idioms luau_idioms_check
spawn run middle-pin middle_pin
spawn run lint-units lint_units_check
spawn run tree-shape sh "$ENGINE/tools/lint-tree.sh"
spawn run terms terms_check
spawn run doc-budget doc_budget_check
spawn run engine-revision sh "$PACK/tools/lint-engine-revision.sh"

# Read here, once, so no lane's subshell asks cargo again.
for reader in build bake content hints maps lint-assets roster pack-ui-build \
  specs ui-fixture-drift ui-shots pack-node; do
  want "$reader" && { engine_target; break; }
done
if [ -n "$ENGINE_TARGET" ]; then
  ENGINE_GUI_TARGET=${ENGINE_GUI_TARGET:-$ENGINE_TARGET/gate/gui}
fi

run build build_check || BUILD="build failed"
# `run` is also true for a lane it did not run: only a build THIS run
# executed lets the lanes skip cargo.
grep -qx build "$RAN" && ENGINE_BUILT=1
if [ "$ENGINE_BUILT" = 1 ]; then
  LUNATIC_XTASK_BIN=$(engine_bin xtask) && export LUNATIC_XTASK_BIN
fi
if [ "$ENGINE_BUILT" = 1 ] && ui_shot_needs_build; then
  UI_SHOT_BUILT=1
fi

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
    ui-fixture-drift ui-shots world-pointer push-motion lobby-live \
    staff-round-live storage-live perspectives-live; do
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
stage_stop_if_failed

# The roster document is promised to its readers only once THIS run has
# written it: a reader handed the path must never be handed a file an
# earlier run left behind. `roster.done` tells the interface chain the
# roster lane has settled, whatever its outcome; `roster.ok` that THIS
# run wrote the roster document.
roster_chain() {
  if want roster; then
    if [ -n "$BAKE" ]; then
      blocked roster "$BAKE"
    elif run roster roster_check; then
      : > "$RUN_DIR/roster.ok"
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
# reads IT: tools/test-ui-*.mjs, ui-fixture-drift and UI-pressing specs
# read ui/bundle.json. Whatever stopped the bake stopped this too, so one
# reason carries both to every lane downstream (ui_built_reason).
ui_built_reason() {
  if grep -qx pack-ui-build "$FAILED"; then
    echo "pack-ui-build failed"
  else
    printf '%s\n' "$BAKE"
  fi
}
gated "$BAKE" pack-ui-build pack_ui_build_check
UI_BUILT=$(ui_built_reason)
stage_stop_if_failed

# Pack Node checks use the engine SDK, the baked art, the built interface,
# and the served roster, so they wait for the roster lane: LUNATIC_PACK_WEB
# and LUNATIC_ROSTER are set only when this run produced those inputs. The
# wait ends when the roster chain (ROSTER_PID) is gone, settled or not.
ui_chain() {
  want pack-node || return 0
  roster_lost=
  until [ -f "$RUN_DIR/roster.done" ]; do
    if [ -z "$ROSTER_PID" ] || ! alive "$ROSTER_PID"; then
      [ -f "$RUN_DIR/roster.done" ] ||
        roster_lost="the roster chain exited before the roster lane settled"
      break
    fi
    sleep 1
  done
  [ -f "$RUN_DIR/roster.ok" ] && export LUNATIC_ROSTER=$ROSTER
  pack_node_reason=$UI_BUILT
  [ -n "$pack_node_reason" ] || pack_node_reason=$roster_lost
  gated "$pack_node_reason" pack-node pack_node_check
}

# Content, every map, the sprite names, both chains, generated-fixture
# drift and the Luau specs run side by side once the build, bake and UI
# bundle exist. `hints` fails a click a player cannot see coming.
rm -f "$RUN_DIR/roster.done" "$RUN_DIR/roster.ok"
spawn gated "$BAKE" content server test "$PACK" --load-only --web "$PACK_WEB"
spawn gated "$BAKE" hints server hints --strict "$PACK"
spawn gated "$BAKE" maps map_fixture_check
spawn gated "$BAKE" lint-assets server lint-assets "$PACK" --web "$PACK_WEB"
spawn roster_chain
ROSTER_PID=$SPAWN_PID
spawn ui_chain
spawn gated "$UI_BUILT" ui-fixture-drift ui_fixture_drift_check
spawn gated "$BAKE" specs spec_fixture_check
join_spawned
[ -f "$RUN_DIR/roster.ok" ] && export LUNATIC_ROSTER=$ROSTER
stage_stop_if_failed

if want ui-shots; then
  if stopped ui-shots; then
    :
  elif [ -n "$UI_BUILT" ]; then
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
stage_stop_if_failed

# Each live browser lane has its own scratch directory and loopback ports.
live_lane_run() {
  ll_lane=$1
  want "$ll_lane" || return 0
  stopped "$ll_lane" && return 0
  ll_fixture=
  case "$ll_lane" in
    world-pointer) ll_fixture=$PACK/tests/fixtures/world-pointer.json ;;
    push-motion) ll_fixture=$PACK/tests/fixtures/push-motion.json ;;
  esac
  if [ -n "$ll_fixture" ] && [ ! -f "$ll_fixture" ]; then
    # This pack SHIPS both fixtures; their absence is a deleted check,
    # not a pack that declares none.
    status_line 'FAIL  %-22s %8s\n' "$ll_lane" -
    { run_log_stamp "$ll_lane"; echo "$ll_fixture is missing: this pack ships it"; } > "$LOGS/$ll_lane.log"
    lane_failed "$ll_lane" 1
    return 0
  fi
  if [ -n "$UI_BUILT" ]; then
    blocked "$ll_lane" "$UI_BUILT"
    return 0
  fi
  if [ -n "$LIVE_PAIR_SKIP" ]; then
    skip "$ll_lane" "$LIVE_PAIR_SKIP" "$ll_lane browser check ($LIVE_PAIR_SKIP)"
    return 0
  fi
  case "$ll_lane" in
    world-pointer) run world-pointer world_pointer_check ;;
    lobby-live) run lobby-live node "$PACK/tools/live/lobby-live.mjs" "$ENGINE" --web "$PACK_WEB" ;;
    staff-round-live) run staff-round-live node "$PACK/tools/live/staff-round-live.mjs" "$ENGINE" --web "$PACK_WEB" ;;
    storage-live) run storage-live node "$PACK/tools/live/storage-live.mjs" "$ENGINE" --web "$PACK_WEB" ;;
    perspectives-live) run perspectives-live node "$PACK/tools/live/perspectives-live.mjs" "$ENGINE" --web "$PACK_WEB" ;;
    push-motion) run push-motion push_motion_check ;;
  esac
}

LIVE_PAIR_SKIP=
if [ ! -f "$STOP" ] && [ -z "$UI_BUILT" ]; then
  for lane in world-pointer lobby-live staff-round-live storage-live perspectives-live push-motion; do
    if want "$lane"; then
      LIVE_PAIR_SKIP=$(live_pair_skip)
      break
    fi
  done
fi

# On Windows, competing Chrome sessions can miss the frames of a short throw.
live_jobs=${GATE_LIVE_JOBS:-}
if ! [ "$live_jobs" -ge 0 ] 2>/dev/null; then
  case "$(uname -s 2>/dev/null)" in
    MINGW* | MSYS* | CYGWIN*) live_jobs=1 ;;
    *) live_jobs=5 ;;
  esac
fi
[ "$live_jobs" -gt 0 ] || live_jobs=1
live_count=0
for lane in world-pointer lobby-live staff-round-live storage-live perspectives-live; do
  want "$lane" || continue
  if [ "$live_count" -ge "$live_jobs" ]; then
    join_spawned
    live_count=0
  fi
  spawn live_lane_run "$lane"
  live_count=$((live_count + 1))
done
join_spawned
stage_stop_if_failed

live_lane_run push-motion

total=$(took "$(( $(now_ms) - gate_start ))")

skipped_phrases() {
  tr '\n' ';' < "$SKIPPED" | sed 's/;$//; s/;/, /g'
}

# seal_run_log VERDICT -- what the run left unverified, then the verdict,
# into run.log (the engine's tools/gate/run-log.sh).
seal_run_log() {
  [ -s "$INCONCLUSIVE" ] && run_log_note "inconclusive, so unverified: $(cat "$INCONCLUSIVE")"
  [ -s "$BLOCKED" ] && run_log_note "blocked, so unverified: $(tr '\n' ' ' < "$BLOCKED" | sed 's/ $//')"
  [ -s "$OMITTED" ] && run_log_note "omitted, so unverified: $(tr '\n' ' ' < "$OMITTED" | sed 's/ $//')"
  [ -s "$SKIPPED" ] && run_log_note "skipped, so unverified: $(skipped_phrases)"
  [ -s "$KEPT" ] && run_log_note "kept, green before on these inputs: $(tr '\n' ' ' < "$KEPT" | sed 's/ $//')"
  run_log_close "$(printf '%s' "$1" | sed 's/ *$//')" "$total"
  # A red run's green lanes are kept too: its rerun runs only the rest.
  prune_deferred_carry
  carry_seal
}

if [ -s "$INCONCLUSIVE" ]; then
  if [ "$VERBOSE" != 1 ]; then
    cat "$LOGS/push-motion.log"
  fi
  # A separate failure still takes precedence over a missing measurement.
  if [ ! -s "$FAILED" ]; then
    printf '\nGATE INCONCLUSIVE in %s: push-motion\nlogs: %s\n' "$total" "$LOGS" >&2
    seal_run_log "GATE INCONCLUSIVE: push-motion"
    exit 75
  fi
fi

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
if [ "$SELECTS_ALL" != 1 ]; then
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
