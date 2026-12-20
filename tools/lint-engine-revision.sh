#!/bin/sh
# Verify `assets/lunatic-revision` names a 40-hex commit reachable from
# HEAD in the lunatic engine checkout ($LUNATIC_ENGINE, else the sibling
# `../lunatic`). Mirrors `assets/tg-revision` (the engine's
# crates/xtask/src/provenance.rs).
#
# Override inputs for unit tests with `PACK_ROOT` / `ENGINE_REVISION_FILE`
# and `LUNATIC_ENGINE` (or pass the engine path as $1).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 1
PACK=$(CDPATH= cd -- "${PACK_ROOT:-$SCRIPT_DIR/..}" 2>/dev/null && pwd) || {
  echo "lint-engine-revision: pack root not found: ${PACK_ROOT:-$SCRIPT_DIR/..}" >&2
  exit 1
}
PIN_FILE=${ENGINE_REVISION_FILE:-$PACK/assets/lunatic-revision}
ENGINE_ARG=${1:-${LUNATIC_ENGINE:-$PACK/../lunatic}}

if [ ! -f "$PIN_FILE" ] || [ ! -r "$PIN_FILE" ]; then
  echo "lint-engine-revision: missing or unreadable $PIN_FILE" >&2
  exit 1
fi

pin=$(LC_ALL=C awk '
  NR == 1 && length($0) == 40 && $0 ~ /^[0-9a-f]+$/ { rev = $0 }
  END {
    if (NR != 1 || rev == "") exit 1
    print rev
  }
' "$PIN_FILE") || {
  echo "lint-engine-revision: invalid $PIN_FILE: want one lowercase 40-hex git revision" >&2
  exit 1
}

# Reject unexpected bytes (e.g., embedded NUL) that awk line splitting could hide.
bytes=$(wc -c < "$PIN_FILE" | tr -d '[:space:]')
lines=$(wc -l < "$PIN_FILE" | tr -d '[:space:]')
case "$bytes:$lines" in
  40:0 | 41:1) ;;
  *)
    echo "lint-engine-revision: invalid $PIN_FILE: want one lowercase 40-hex git revision" >&2
    exit 1
    ;;
esac

ENGINE=$(CDPATH= cd -- "$ENGINE_ARG" 2>/dev/null && pwd) || {
  echo "lint-engine-revision: engine checkout not found: $ENGINE_ARG (set LUNATIC_ENGINE)" >&2
  exit 1
}

ENGINE_PARENT=$(dirname -- "$ENGINE")
if ! head_rev=$(GIT_CEILING_DIRECTORIES="$ENGINE_PARENT" git -C "$ENGINE" rev-parse --verify -q HEAD 2>/dev/null); then
  echo "lint-engine-revision: $ENGINE is not a git checkout with a valid HEAD" >&2
  exit 1
fi

obj_type=$(GIT_CEILING_DIRECTORIES="$ENGINE_PARENT" git -C "$ENGINE" cat-file -t "$pin" 2>/dev/null || true)
if [ "$obj_type" != commit ]; then
  echo "lint-engine-revision: pinned revision $pin ($PIN_FILE) is not a commit in $ENGINE (HEAD is $head_rev)" >&2
  exit 1
fi

if ! GIT_CEILING_DIRECTORIES="$ENGINE_PARENT" git -C "$ENGINE" merge-base --is-ancestor "$pin" HEAD 2>/dev/null; then
  echo "lint-engine-revision: pinned revision $pin ($PIN_FILE) is not reachable from HEAD ($head_rev) in $ENGINE" >&2
  exit 1
fi

echo "lint-engine-revision: $pin is reachable from HEAD ($head_rev)"
