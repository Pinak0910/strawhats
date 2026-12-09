#!/usr/bin/env bash
# Asserts the docs anchors table from PLAN.md (case-insensitive fixed strings). Usage: bash tests/docs.sh [name-filter]
# These check that the words are there; Robin reads the docs for meaning (AC-10).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$REPO" || exit 1

# need <file> <phrase...>: every phrase must appear in the file; lacks <file> <phrase...>: none may
need() {
  local f="$1" p missing=""; shift
  [[ -f "$f" ]] || fail "$f does not exist"
  for p in "$@"; do grep -qiF -- "$p" "$f" || missing+=" '$p'"; done
  [[ -z "$missing" ]] || fail "$f lacks:$missing"
}
lacks() {
  local f="$1" p found=""; shift
  [[ -f "$f" ]] || fail "$f does not exist"
  for p in "$@"; do ! grep -qiF -- "$p" "$f" || found+=" '$p'"; done
  [[ -z "$found" ]] || fail "$f must not contain:$found"
}
AGENTS=(agents/*.md)

test_ac1_agents_have_effort_medium_and_models_unchanged() {
  (( ${#AGENTS[@]} == 7 )) || fail "expected 7 agent files, found ${#AGENTS[@]}"
  local a; for a in "${AGENTS[@]}"; do grep -qx 'effort: medium' "$a" || fail "$a lacks the line 'effort: medium'"; done
  git rev-parse --verify -q main >/dev/null || fail "no 'main' branch to diff agents against"
  local base; base="$(git merge-base main HEAD)" || fail "no merge-base with main"
  local f old new
  for f in "${AGENTS[@]}"; do
    old="$(git show "$base:$f" 2>/dev/null | grep -m1 '^model:')"; new="$(grep -m1 '^model:' "$f")"
    case "$f" in
      agents/nami.md|agents/robin.md) [[ "$old" == "model: opus" && "$new" == "model: sonnet" ]] || fail "$f must change model opus->sonnet (was '$old', now '$new')" ;;
      *) [[ "$old" == "$new" ]] || fail "$f model changed unexpectedly ('$old' -> '$new')" ;;
    esac
  done
}
test_ac10_go_skill_and_playbooks() {
  need skills/go/SKILL.md "feature flow" "bugfix flow" "rework loop" "ESCALATION.md" "Robin APPROVE" "no BLOCKING" "PR.md" \
    "at most 10 lines" "plan attack: 1 revision" "huddle: 1 proposal each" "1 critique swap" "pair review: 2 rounds" \
    "gate rework: 3 rounds" "DECISION" "strawhats scope" "strawhats board" "Luffy does not merge slices" \
    "final cut runs only after Robin APPROVE" "diff since the last round"
  lacks skills/go/SKILL.md "15 lines"
  need playbooks/feature.md "Chopper is not in the feature flow"
  need playbooks/bugfix.md "Luffy picks" "failing test"
}
test_ac11_robin_runs_tests_and_shows_evidence() {
  need agents/robin.md "run the test and lint commands yourself" "## Evidence" "tail -n 40"
}
test_ac12_every_agent_tracks_and_caps_handoffs() {
  local a; for a in "${AGENTS[@]}"; do need "$a" "at most 10 lines" "strawhats task start" "strawhats task tick" "strawhats task done" "strawhats say"; done
  need agents/nami.md "Owns:"
  need agents/brook.md "estimated vs actual"
}
test_ac13_readme_crew_soul_and_user_skill() {
  need CREW.md "Nothing ever auto-merges" "only at AC boundaries" "point to files" "guard-git"
  lacks CREW.md "merging slices"
  need souls/luffy.md "strawhats scope" "strawhats board"
  need user-skills/strawhats/SKILL.md "strawhats board"
  need README.md "strawhats task start" "strawhats say" "strawhats board" "strawhats scope" "STRAWHATS_PROTECTED" \
    "STRAWHATS_AUTO_MERGE" "STRAWHATS_STALL_MIN" "guard-git"
}

test_tok_docs() {
  need skills/go/SKILL.md "strawhats tokens" "one call per wave"
  need agents/brook.md "tokens per member"
  need README.md "strawhats tokens" "luffy: n/a" "negative"
}

run_tests "${1:-}"
