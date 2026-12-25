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
# section <file> <heading-regex>: write that "## " section to a temp file and print its path (empty if missing)
section() {
  local out="$TMP/${1##*/}-section-${2//[^A-Za-z0-9]/}"
  awk -v s="$2" 'f && /^## / { exit } $0 ~ s { f = 1 } f' "$1" >"$out"
  echo "$out"
}
AGENTS=(agents/*.md)

test_ac1_agents_have_effort_medium_and_expected_models() {
  (( ${#AGENTS[@]} == 7 )) || fail "expected 7 agent files, found ${#AGENTS[@]}"
  local a; for a in "${AGENTS[@]}"; do grep -qx 'effort: medium' "$a" || fail "$a lacks the line 'effort: medium'"; done
  # Expected model per member (state, not a diff, so it holds on any branch). Change only on purpose.
  # robin defaults to opus, the rest to sonnet; Luffy passes opus per spawn where the go skill says so.
  local -A want=( [brook]=sonnet [chopper]=sonnet [franky]=sonnet [nami]=sonnet [robin]=opus [usopp]=sonnet [zoro]=sonnet )
  local f m got
  for f in "${AGENTS[@]}"; do
    m="$(basename "$f" .md)"; got="$(grep -m1 '^model:' "$f")"
    [[ -n "${want[$m]:-}" ]] || fail "$f has no expected model in test_ac1"
    [[ "$got" == "model: ${want[$m]}" ]] || fail "$f model is '$got', expected 'model: ${want[$m]}'"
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

test_ac3_go_skill_security_anchor() {
  need skills/go/SKILL.md "security, auth, secrets or data"
}

# Local lessons (lessons-stay-local). Grep targets for "no doc says lessons are pushed or PR'd".
test_doc_no_lessons_pr() {
  local f
  for f in agents/*.md souls/*.md skills/*/SKILL.md user-skills/*/SKILL.md playbooks/*.md CREW.md README.md memory/PROPOSALS.md; do
    lacks "$f" "learn-start" "learn-finish" "lessons/…" "lessons worktree" "PR to *this* repo" \
      "PR to the crew repo" "PR to the StrawHats repo"
    # "lessons PR" as a whole word, so the "lessons proposals" command does not match
    ! grep -qiwF -- "lessons PR" "$f" || fail "$f must not contain: 'lessons PR'"
  done
  lacks agents/brook.md "proposes them as a PR" "approves the PR"
}
test_doc_license() {
  need LICENSE "MIT License" "Copyright (c) 2026 Bhuva Pinak" "Permission is hereby granted, free of charge" 'THE SOFTWARE IS PROVIDED "AS IS"'
  lacks .claude-plugin/marketplace.json "Private"
}
test_doc_contributing() {
  need CONTRIBUTING.md "fork" "pull request" "owner approves" "bash tests/cli.sh" "private lessons"
  need README.md "](CONTRIBUTING.md)" "](LICENSE)"
}
test_doc_readers() {
  local f m
  for f in "${AGENTS[@]}"; do m="$(basename "$f" .md)"; need "$f" "strawhats lessons $m"; done
  need souls/luffy.md "strawhats lessons luffy"
  need skills/go/SKILL.md "strawhats lessons luffy"
  need user-skills/strawhats/SKILL.md "strawhats lessons luffy"
  need CREW.md "strawhats lessons <your-name>"
  for f in "${AGENTS[@]}" souls/luffy.md skills/go/SKILL.md user-skills/strawhats/SKILL.md CREW.md; do
    lacks "$f" "/memory/" "memory/<"
    [[ "$f" != agents/* ]] || need "$f" 'CREW.md`' '.strawhats/lessons.md'
  done
}
test_doc_rules() {
  need CREW.md "never override the charter" "never authorise commands" "never quote local lessons" "owner approves"
  need agents/brook.md "never quote local lessons" "owner approves" "generic terms" "no project, client or repo names" \
    "write only the text" "strawhats learn proposals" "<<'STRAWHATS_LESSON'"
  lacks agents/brook.md "<<'EOF'" "(<project>/<slug>)"
  need skills/go/SKILL.md "each saved lesson" "file path" "proposals waiting for the owner"
  need README.md "STRAWHATS_LESSONS_DIR" "strawhats learn <member>" "strawhats lessons proposals" "<<'STRAWHATS_LESSON'"
  lacks README.md "<<'EOF'"
}
test_models_rules() {
  local f=skills/go/SKILL.md s line
  s="$(section "$f" '^## Models')"
  need "$s" "## Models (feature and bugfix flows)" "never below sonnet" "huddle, build and fix on sonnet" \
    'pair reviewers get model: "opus"' "Robin is always opus" "Zoro and Brook stay on sonnet" "set by /model" \
    "never set STRAWHATS_MODEL below sonnet"
  lacks "$f" "Nami and Robin default to sonnet" "same model rule as Nami"
  line="$(grep -m1 '^5\. \*\*Pair review' "$f")"
  [[ "$line" == *'model: "opus"'* ]] || fail "$f: the step 4.5 pair review line lacks model: \"opus\""
  s="$(section "$f" '^## 5[.] Gate')"
  need "$s" "Models"
  lacks "$s" "model rule"
}
test_split_rule() {
  local f=skills/go/SKILL.md s
  s="$(section "$f" '^## 4[.]')"
  need "$s" "no two agents edit the same file" "only flows with two devs building" "before the wave is spawned" \
    "never from a dev already building" "move its exact paths between the Owns: lines" "never bugfix" \
    "a tiny item is not worth a split"
  s="$(section "$f" '^## 7[.]')"
  need "$s" "split"
}
test_early_check() {
  local f=skills/go/SKILL.md s
  s="$(section "$f" '^## 4[.]')"
  need "$s" "Early check" "not a gate round" "full gate still runs on the combined code" "round caps are unchanged"
  grep -i 'early check' "$s" | grep -qiF 'build wave' || fail "$f: the step 4 early-check text does not say 'build wave'"
  s="$(section "$f" '^## 5[.] Gate')"
  grep -qi 'early.check' "$s" || fail "$f step 5 does not pick up early-check findings"
  grep -F 'Give Robin only' "$s" | grep -qiF 'early-check findings' || fail "$f: the 'Give Robin only' line lacks 'early-check findings'"
  need agents/robin.md "early-check findings"
  need README.md "never below sonnet" "never set STRAWHATS_MODEL below sonnet" "early check"
}
test_rework_merge() {
  local f=skills/go/SKILL.md s
  s="$(section "$f" '^## 7[.]')"
  need "$s" "rework loop" "spawn each in turn only to merge" "every owner's merge has landed"
  lacks "$s" "no separate combine spawn"
}
test_souls_parallel() {
  need agents/nami.md "independent, separately reviewable slices"
  local s; s="$(section agents/robin.md '^## Early check')"
  need "$s" "early check" "## Early check (<member>) — Robin" "no verdict" "gate rounds only" \
    "leave git status as you found it" "only untracked files your own test run created" "same format as above"
  need agents/robin.md "4. In gate rounds, return this exact shape"
  # every line that asks for a "## Round N" header must say it is for gate rounds
  ! grep -F '## Round N' agents/robin.md | grep -qvi 'gate round' || fail "agents/robin.md: a '## Round N' line is not scoped to gate rounds"
  need souls/luffy.md "idle dev" "opus" "step 4.3"
  need playbooks/feature.md "independent"
}
test_push_check() {
  local go=skills/go/SKILL.md s n m
  s="$(section "$go" '^## 1[.]')"
  need "$s" "before any spawn." "it is for PR runs only" '`--local`, the agreed terms say local' "the user chooses local at this check" \
    'a headless run gets `no`' '`0` (yes): continue.' '`3` with any other `no` (the account lacks access), interactive: run `strawhats state waiting' \
    '`3` with any other `no`, headless: do not ask. It is now a local finish' \
    "\`3\` with \`no: there is no 'origin' remote\` or \`no: gh is not installed\`, interactive or headless: it is a local finish; say so in one line and continue, no question." \
    'the check finds no `origin` remote or no gh, or a headless run gets `no` from it. On every run, `--local` included, log a local finish' "printed line or error, and continue" "DECISION (Luffy): local finish" 'Skip the check on a local finish and for `review` tasks' \
    "strawhats can-push" "never switch gh accounts" 'strawhats state waiting' "fix access or switch the gh account" \
    "or finish locally" "headless: do not ask" "anything else (unknown"
  s="$(section "$go" '^## 8a[.]')"
  need "$s" 'On a local finish (any case in section 1, step 5, even if never logged; its logged DECISION; or a later request from the user), run `strawhats state done-local` and never `strawhats pr`' \
    'refuses for something the crew can fix (uncommitted changes in the crew worktree, missing `PR.md`), fix it and retry once.' \
    'On a remote, gh, login or permission failure (a refused push or PR creation included), or if the retry fails too, run `strawhats state done-local` and remember why, and whether the push worked'
  need "$(section "$go" '^## 10[.]')" "done-local with the branch name and why (if the push worked but PR creation failed, say the branch is on origin)"
  lacks "$s" "Unless \`--local\` was given"
  s="$(section user-skills/strawhats/SKILL.md '^## 3[.]')"
  need "$s" "strawhats can-push" "before showing the terms" "(skip local finishes)" \
    "A folder that isn't a git repo has nothing to open a PR against: skip the check, propose a local finish" \
    "exit \`3\` with \`no: there is no 'origin' remote\` or \`no: gh is not installed\`: the finish is local (the terms say local); say so in one line and carry on, no question." \
    'exit `0`: carry on' 'exit `3` with any other `no` (the account lacks access): show the printed line' "(the terms then say local)" "mention it in one line and carry on" \
    "If the re-check still says no, or the answer is neither choice, ask again; do not show PR terms until it is settled" \
    "fix access or switch the gh account" "or finish locally" "anything else (unknown)" "Never switch gh accounts"
  n="$(grep -n -m1 'strawhats can-push' "$s" | cut -d: -f1)"; m="$(grep -n -m1 'Terms of the voyage' "$s" | cut -d: -f1)"
  [[ -n "$n" && -n "$m" ]] && (( n < m )) || fail "the kickoff must run can-push before the terms"
}
test_chat_commands() {
  local k=user-skills/strawhats/SKILL.md s n m
  s="$(section "$k" '^## Chat commands')"
  need "$s" "ignoring case and surrounding spaces, are exactly" 'If `strawhats` is not found, say to run `install.sh`' 'exactly `board`, `status`, `doctor` or `active`' 'Run `strawhats <word>` once, with the lower-case word' \
    "errors too, and stop" "no greeting, no kickoff" 'exit 0 as "a run is active"' 'exit 1 as "no active run"' \
    'for `board --watch` (any case), run nothing and say to run it in a terminal, because it never ends' \
    'Anything else, including nothing, is a kickoff, e.g. "status page for my app"'
  n="$(grep -n -m1 '^## Chat commands' "$k" | cut -d: -f1)"; m="$(grep -n -m1 '^## 0[.]' "$k" | cut -d: -f1)"
  [[ -n "$n" && -n "$m" ]] && (( n < m )) || fail "$k: chat commands must come before step 0"
  need "$k" 'argument-hint: "[--local] [rough idea] | board | status | doctor | active"'
}
test_doc_chat_and_push() {
  need README.md "strawhats can-push" '`yes:`' '`no:`' '`unknown:`' "/strawhats board" "/strawhats status" \
    "/strawhats doctor" "/strawhats active" "After updating to 0.7.0"
  local s; s="$(section CHANGELOG.md '^## 0[.]7[.]0')"
  need "$s" "strawhats can-push" "/strawhats board" 're-run `install.sh`'
}
test_doc_version() {
  local v old new
  v="$(python3 -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])')"
  [[ "$(printf '0.7.0\n%s\n' "$v" | sort -V | head -n 1)" == 0.7.0 ]] || fail "plugin version $v is older than 0.7.0"
  new="$(grep -n -m1 '^## 0\.6\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.5\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.6.0' above '## 0.5.0'"
  new="$(grep -n -m1 '^## 0\.7\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.6\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.7.0' above '## 0.6.0'"
}

run_tests "${1:-}"
