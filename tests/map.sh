#!/usr/bin/env bash
# Tests for `strawhats map`: sources tests/map/*.sh. Usage: bash tests/map.sh [name-filter | cost]
# Safe by construction: temp HOME/XDG/gitconfig, temp repos, stub claude and gh on PATH.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SH="$REPO/bin/strawhats"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg/config" XDG_STATE_HOME="$TMP/xdg/state" \
       XDG_DATA_HOME="$TMP/xdg/data" XDG_CACHE_HOME="$TMP/xdg/cache"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$TMP/bin"
export GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name "Test"; git config --global user.email "t@example.com"
git config --global init.defaultBranch main; git config --global commit.gpgsign false
unset STRAWHATS_PROTECTED STRAWHATS_AUTO_MERGE STRAWHATS_EFFORT STRAWHATS_MODEL STRAWHATS_HEADLESS \
      STRAWHATS_STALL_MIN STRAWHATS_TASK_TTL_MIN STRAWHATS_BOARD_INTERVAL STRAWHATS_EXTRA_TOOLS STRAWHATS_LESSONS_DIR \
      STRAWHATS_BRIEF_LESSONS
export STRAWHATS_HOME="$REPO"

# stubs: claude and gh only record their arguments
export CALLS="$TMP/calls"
printf '#!/bin/sh\nprintf "claude %%s\\n" "$*" >> "$CALLS"\necho stub-claude-output\n' > "$TMP/bin/claude"
printf '#!/bin/sh\nprintf "gh %%s\\n" "$*" >> "$CALLS"\nexit 1\n' > "$TMP/bin/gh"
chmod +x "$TMP/bin/claude" "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

# new_repo: temp git repo on main with one commit and no started run; cd into it; sets R and SD
new_repo() {
  R="$(mktemp -d "$TMP/repo.XXXXXX")"; cd "$R" || exit 1
  git init -q -b main; echo base > README.md; git add -A; git commit -q -m "chore: base"
  SD="$R/.strawhats"
}

for f in "$REPO"/tests/map/*.sh; do source "$f" || { echo "cannot load $f" >&2; exit 1; }; done

if [[ "${1:-}" == cost ]]; then
  declare -F map_cost >/dev/null || { echo "map_cost is not defined in tests/map/*.sh" >&2; exit 1; }
  map_cost
else
  run_tests "${1:-}"
fi
