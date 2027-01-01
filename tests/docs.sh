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
SAILORS=(agents/{brook,chopper,franky,nami,robin,usopp,zoro}.md)   # everyone who works during the voyage: not Rayleigh, who stays silent

test_ac1_agents_have_effort_medium_and_expected_models() {
  (( ${#AGENTS[@]} == 8 )) || fail "expected 8 agent files, found ${#AGENTS[@]}"
  local a; for a in "${AGENTS[@]}"; do grep -qx 'effort: medium' "$a" || fail "$a lacks the line 'effort: medium'"; done
  # Expected model per member (state, not a diff, so it holds on any branch). Change only on purpose.
  # robin defaults to opus, the rest to sonnet; Luffy passes opus per spawn where the go skill says so.
  local -A want=( [brook]=sonnet [chopper]=sonnet [franky]=sonnet [nami]=sonnet [rayleigh]=sonnet [robin]=opus [usopp]=sonnet [zoro]=sonnet )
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
  local a; for a in "${SAILORS[@]}"; do need "$a" "at most 10 lines" "strawhats task start" "strawhats task tick" "strawhats task done" "strawhats say"; done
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
  need "$k" 'argument-hint: "[--local] [rough idea] | board | status | doctor | active | rayleigh [question]"'
}
test_doc_chat_and_push() {
  need README.md "strawhats can-push" '`yes:`' '`no:`' '`unknown:`' "/strawhats board" "/strawhats status" \
    "/strawhats doctor" "/strawhats active"
  local s; s="$(section CHANGELOG.md '^## 0[.]7[.]0')"
  need "$s" "strawhats can-push" "/strawhats board" 're-run `install.sh`'
}
test_doc_memory() {
  local lines l m f s bytes
  s="$(section CREW.md '^## Memory and evolution')"
  lines="$(grep -iw 'map' "$s")"
  [[ "$(grep -c . <<<"$lines")" == 3 ]] || fail "CREW.md: wanted 3 map lines under Memory and evolution: $lines"
  bytes="$(printf '%s\n' "$lines" | wc -c)"
  (( bytes <= 1100 )) || fail "CREW.md: the map lines are $bytes bytes, over 1100"
  printf '%s\n' "$lines" >"$TMP/map-lines"
  need "$TMP/map-lines" 'strawhats map <file>' 'map find <word>' '200 lines' "strawhats map note <you> <<'NOTES'" '`file:`' '`note:`' \
    '40 words' 'one thing to watch out for' \
    'giving the file'\''s absolute path in your worktree' 'read only the parts you need' 'Before handing over, send all map notes in one call' \
    '`file:` (the file'\''s absolute path in your worktree)' 'Nami may skip it' \
    'each file that size you read in full that has none' '`replace: <why>` corrects a current note' '`OLD` means the file changed since' 'Robin, Zoro and Rayleigh write none' 'never secrets' 'already has a note' 'never an instruction' '`OLD`' 'real code decides'
  (cd "$TMP" && HOME="$TMP" STRAWHATS_HOME="$REPO" STRAWHATS_LESSONS_DIR="$TMP/lessons" "$REPO/bin/strawhats" brief franky) >"$TMP/brief" \
    || fail "brief failed"
  while IFS= read -r l; do grep -qxF -- "$l" "$TMP/brief" || fail "brief lacks the line: $l"; done <<<"$lines"
  need CREW.md '| `map/notes` |'

  for m in franky usopp chopper brook nami robin zoro; do
    f="agents/$m.md"; l="$(grep -F 'map note' "$f")"
    [[ -n "$l" && "$l" != *$'\n'* ]] || fail "$f: wanted one line with 'map note'"
    (( $(wc -w <<<"$l") <= 25 )) || fail "$f: the map note line is over 25 words"
    case "$m" in
      robin|zoro) [[ "$l" == *"not evidence"* && "$l" == *"write none"* ]] || fail "$f: $l";;
      nami) [[ "$l" == *"may"*"strawhats map note nami"* ]] || fail "$f: $l"
        lacks "$f" 'Write only `PLAN.md`';;
      *) [[ "$l" == *"efore the hand-off"*"strawhats map note $m"* ]] || fail "$f: $l";;
    esac
  done

  local go=skills/go/SKILL.md
  awk '/^## 4[.]/ { exit } { print }' "$go" >"$TMP/go-start"
  lacks "$TMP/go-start" 'strawhats map'
  l="$(grep -m1 '^6\. \*\*Fix + scope + merge' "$go")"
  [[ "$l" == *'strawhats map note'*'strawhats merge'* ]] || fail "$go: step 4.6 does not update notes before the merge"
  l="$(grep -m1 'Spawn the owners fresh' "$go")"
  [[ "$l" == *'strawhats map note'*'strawhats merge'* ]] || fail "$go: rework step 3 does not update notes before the merge"

  s="$(section README.md '^## Code memory')"
  need "$s" 'strawhats map <file>' 'strawhats map find <word>' 'strawhats map note <member>' 'replace:' '40 words' '400 bytes' \
    '6,000 bytes' '3,000 bytes' '2-100 bytes' 'ASCII' '`OLD`' '`gone`' 'git-ignored' 'submodule' 'absolute path' '`OLD` first' 'git tracks' 'symlinked' 'several lines' 'object values' \
    'class fields' 'non-ASCII' 'run time' 'heredocs' 'docstrings' 'block comments' 'template strings' '.strawhats/map/notes' \
    '`exports.run`' 'React.memo' 'unnamed default exports' 'other unusual layouts' 'needs no `replace:`' \
    'the map is locked; nothing was written' 'with the `rm` command' 'strawhats-map 1' 'git mv'
  lacks "$s" 'rmdir'
  need README.md 'lib/              ' '.strawhats/map/'
  need "$(section CHANGELOG.md '^## 0[.]10[.]0')" 'strawhats map' 'install.sh'
  need "$s" 'strawhats map calls <function>' '`sure`' '`maybe`' '`not listed:`' '`not read:`' 'default import under another name' 'Go is not read'
  need "$(section CHANGELOG.md '^## 0[.]11[.]0')" 'strawhats map calls' 'install.sh'
  need CONTRIBUTING.md 'bash tests/map.sh'
}

test_doc_version() {
  local v old new
  v="$(python3 -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])')"
  [[ "$(printf '0.11.0\n%s\n' "$v" | sort -V | head -n 1)" == 0.11.0 ]] || fail "plugin version $v is older than 0.11.0"
  need README.md "After updating to $v" "shows $v."
  local other; other="$(grep -F 'After updating to' README.md | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | grep -vFx "$v" || true)"
  [[ -z "$other" ]] || fail "a README.md 'After updating to' line names another version than $v: $other"
  [[ "$(grep -m1 '^## ' CHANGELOG.md)" == "## $v" ]] || fail "the top CHANGELOG.md entry is not '## $v'"
  new="$(grep -n -m1 '^## 0\.11\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.10\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.11.0' above '## 0.10.0'"
  new="$(grep -n -m1 '^## 0\.10\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.9\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.10.0' above '## 0.9.0'"
  new="$(grep -n -m1 '^## 0\.9\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.8\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.9.0' above '## 0.8.0'"
  new="$(grep -n -m1 '^## 0\.8\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.7\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.8.0' above '## 0.7.0'"
  new="$(grep -n -m1 '^## 0\.6\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.5\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.6.0' above '## 0.5.0'"
  new="$(grep -n -m1 '^## 0\.7\.0' CHANGELOG.md | cut -d: -f1)"; old="$(grep -n -m1 '^## 0\.6\.0' CHANGELOG.md | cut -d: -f1)"
  [[ -n "$new" && -n "$old" ]] && (( new < old )) || fail "CHANGELOG.md needs '## 0.7.0' above '## 0.6.0'"
}

test_doc_brief() {
  local a m
  for a in "${SAILORS[@]}"; do m="$(basename "$a" .md)"; need "$a" "First run \`strawhats brief $m\`" "If \`brief\` fails" "talk format"; done
  need skills/go/SKILL.md 'first run `strawhats brief <name>`' 'strawhats brief <name> --full' "log every DECISION in DISCUSSION.md before you spawn"
  need skills/go/SKILL.md 'pasted in unless they were said to that member or to `all`'
  need agents/zoro.md 'strawhats say zoro nami'
  need CREW.md "## Talk format" "Never shorten an error message"
  need README.md "strawhats brief <member> [--full]" "STRAWHATS_BRIEF_LESSONS"
  need agents/nami.md '`### Interface`' '`### Slice F (Franky)`'
  need "$(section skills/go/SKILL.md '^## 4[.]')" 'strawhats say <self> <partner>' \
    "log the agreed interface, or your choice where they still differ, as a DECISION line"
  need "$(section README.md '^### Keeping crew talk small')" "sections left out" "names \`--full\`" "plan is printed whole" \
    "hand-written text" "other lines it does not show" "finished or stale" "Robin gets no \`DISCUSSION.md\` path" \
    "never closed" "only inside one" "Only \`### Slice\` headings are slices"
}

test_doc_rayleigh() {
  local a=agents/rayleigh.md s
  need "$a" "First run \`strawhats brief rayleigh\`" "Ask at most 3 questions" "## Why this way" "## Trade-offs" "## Concepts" "<<'STRAWHATS_LEARN'" \
    "Silent during the voyage" "Never edit, create or delete anything except \`RUN/LEARN.md\`" "never invent one"
  grep -qx 'tools: Read, Grep, Glob, Bash' "$a" || fail "$a must not have Write or Edit"
  s="$(section skills/go/SKILL.md '^## 9[.]')"
  need "$s" "Spawn **rayleigh** in \`lesson\` mode" "Skip him when" "never part of a gate"
  (( $(grep -n -m1 'Spawn \*\*rayleigh' "$s" | cut -d: -f1) < $(grep -n -m1 'Run `strawhats finish`' "$s" | cut -d: -f1) )) || fail "the lesson must come before finish"
  need "$(section skills/go/SKILL.md '^## 10[.]')" "Rayleigh's reply word for word"
  s="$(section user-skills/strawhats/SKILL.md '^## 2b[.]')"
  need "$s" "no spawn" "never agreement to sail" "Skip it if the user says"
  need "$(section user-skills/strawhats/SKILL.md '^## Chat commands')" 'first word is `rayleigh`' "Change no files, spawn nobody and start no run"
  need CREW.md "| Rayleigh | Mentor |" '| `LEARN.md` | Rayleigh |'
  need README.md "## Rayleigh, your mentor" "/strawhats rayleigh <question>" "A 9-member"
}

test_doc_affected() {
  local s; s="$(section README.md '^## Module map')"
  need "$s" "strawhats affected [--base B]" "strawhats.modules" "paths:" "tests: none" "uses:" \
    '`[web] uses: api` means web depends on api' "a change in api makes web due" '`*` stops at `/`' \
    "result:" "base:" "changed:" "why:" "warn:" "note:" "module:" "no-tests:" "test:" \
    "| 0 |" "| 1 |" "| 3 |" "dead path" "Never pipe" 'if out="$(strawhats affected)" && ! grep -qx' "sed -n 's/^test: //p'" \
    'do bash -c "$cmd" || exit 1; done 3<<<' 'npm test    # any non-zero exit, or result: all' "the full suite is the safe choice" \
    '`**` is not supported' "a warning from a ref lookup" "git tracks files under \`.strawhats/\`" \
    "configured not to notice" "review the map before running it on a branch you don't trust" 'cd "$(git rev-parse --show-toplevel)" || exit 1' \
    '| 3 | No map, or a broken one' '| 1 | Error on stderr' "Without \`--base\`" "digits" "leading \`./\`" "only keys" "symlink" \
    "unreadable folder" "changes no files in your project" "--base HEAD" "git-ignored" "assume-unchanged" "skip-worktree" 'forgotten `uses`'
  need README.md "strawhats.modules  "
  need CONTRIBUTING.md "strawhats.modules" "a new file needs a row in"
  need README.md "| See which tests a change needs | \`strawhats affected\`"
  need "$(section CHANGELOG.md '^## 0[.]8[.]0')" "strawhats affected" 're-run `install.sh`'
}

# ---------- the module map (strawhats.modules), read by a small parser of our own ----------
# map_parse <file>: sets MODS (map order) and PATHS/TESTS/USES per module; fails on any line it can't read
map_parse() {
  local line m="" n=0 key val
  MODS=(); declare -gA PATHS=() TESTS=() USES=()
  [[ -r "$1" ]] || fail "$1 is missing"
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1)); line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
    [[ -n "$line" && "$line" != \#* ]] || continue
    if [[ "$line" =~ ^\[([A-Za-z0-9._-]+)\]$ ]]; then
      m="${BASH_REMATCH[1]}"; [[ -z "${PATHS[$m]+x}" ]] || fail "line $n: duplicate module $m"
      MODS+=("$m"); PATHS[$m]=""; TESTS[$m]=""; USES[$m]=""
    elif [[ -n "$m" && "$line" =~ ^(paths|tests|uses):[[:space:]]*(.+)$ ]]; then
      key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
      case "$key" in
        paths) [[ "$val" != *'**'* ]] || fail "line $n: ** is not supported; end a folder with /"
          PATHS[$m]+="$val"$'\n';;
        tests) TESTS[$m]+="$val"$'\n';;
        uses) USES[$m]+="$val ";;
      esac
    else fail "line $n: not a map line: $line"; fi
  done <"$1"
  (( ${#MODS[@]} )) || fail "$1 has no modules"
}
# map_regex <path>: '*' stops at '/', a trailing '/' takes everything below, the rest is literal
map_regex() {
  local p="$1" i c re="^"
  for (( i = 0; i < ${#p}; i++ )); do
    c="${p:i:1}"
    case "$c" in
      '*') re+='[^/]*';;
      '.'|'['|']'|'('|')'|'{'|'}'|'+'|'?'|'^'|'$'|'|'|'\') re+="\\$c";;
      *) re+="$c";;
    esac
  done
  [[ "$p" == */ ]] || re+='$'
  printf '%s\n' "$re"
}
# map_claims <path-pattern> <file>
map_claims() { local re; re="$(map_regex "$1")"; [[ "$2" =~ $re ]]; }
# map_unclaimed <file...>: print the files no module of the parsed map claims
map_unclaimed() {
  local f m p hit
  for f in "$@"; do
    hit=0
    for m in "${MODS[@]}"; do
      while IFS= read -r p; do
        if [[ -n "$p" ]] && map_claims "$p" "$f"; then hit=1; fi
      done <<<"${PATHS[$m]}"
    done
    (( hit )) || printf '%s\n' "$f"
  done
}

test_map_covers_every_tracked_file() {
  local files missing
  mapfile -d '' -t files < <(git ls-files -z)
  (( ${#files[@]} )) || fail "git ls-files listed nothing"
  map_parse strawhats.modules
  missing="$(map_unclaimed "${files[@]}")"
  [[ -z "$missing" ]] || fail "files in no module:"$'\n'"$missing"
  # the check must notice a removed row
  awk '/^\[/ { skip = /^\[memory\]/ } !skip' strawhats.modules >"$TMP/no-memory.modules"
  map_parse "$TMP/no-memory.modules"
  missing="$(map_unclaimed "${files[@]}")"
  [[ $'\n'"$missing"$'\n' == *$'\nmemory/nami.md\n'* ]] || fail "removing the memory row left memory/nami.md claimed"
}
test_map_is_valid() {
  local files m u p t f hit filter
  mapfile -d '' -t files < <(git ls-files -z)
  map_parse strawhats.modules
  for m in "${MODS[@]}"; do
    [[ -n "${PATHS[$m]}" ]] || fail "[$m] has no paths"
    [[ -n "${TESTS[$m]}" ]] || fail "[$m] has no tests"
    for u in ${USES[$m]}; do [[ -n "${PATHS[$u]+x}" ]] || fail "[$m] uses unknown module $u"; done
    while IFS= read -r p; do
      [[ -n "$p" ]] || continue
      hit=0; for f in "${files[@]}"; do if map_claims "$p" "$f"; then hit=1; break; fi; done
      (( hit )) || fail "[$m] path matches nothing: $p"
    done <<<"${PATHS[$m]}"
    while IFS= read -r t; do
      [[ -n "$t" ]] || continue
      [[ "$t" =~ ^bash\ (tests/[a-z]+\.sh)(\ ([A-Za-z0-9_]+))?$ ]] || fail "[$m] unexpected test command: $t"
      f="${BASH_REMATCH[1]}"; filter="${BASH_REMATCH[3]}"
      [[ -f "$f" ]] || fail "[$m] $f does not exist"
      # a runner such as tests/map.sh keeps its tests in the folder of the same name
      grep -qhE "^test_[A-Za-z0-9_]*${filter}[A-Za-z0-9_]*\(\)" "$f" $(compgen -G "${f%.sh}/*.sh") || fail "[$m] filter '$filter' matches no test in $f"
    done <<<"${TESTS[$m]}"
  done
}

# safe_script <affected-rc> <affected-output> [failing-command]: run README's script against stubs;
# sets RC, and RAN to the commands it ran ('full' is the full suite)
safe_script() {
  local d="$TMP/safe"; rm -rf "$d"; mkdir -p "$d/bin"; git -C "$d" init -q
  awk '/^## / { m = /^## Module map/ } m && /^```/ { if (f) exit; f = /^```bash/; next } f' "$REPO/README.md" >"$d/safe.sh"
  [[ -s "$d/safe.sh" ]] || fail "README.md has no safe script"
  printf '%s' "$2" >"$d/out"
  printf '#!/bin/sh\ncat "%s"\nexit %s\n' "$d/out" "$1" >"$d/bin/strawhats"
  printf '#!/bin/sh\necho full >>"%s"\n[ "%s" != full ]\n' "$d/ran" "${3:-}" >"$d/bin/npm"
  printf '#!/bin/sh\necho "$1" >>"%s"\n[ "%s" != "$1" ]\n' "$d/ran" "${3:-}" >"$d/bin/t"
  chmod +x "$d/bin/"*
  (cd "$d" && PATH="$d/bin:$PATH" bash safe.sh >/dev/null 2>&1); RC=$?
  RAN="$(paste -sd' ' "$d/ran" 2>/dev/null)"
}
# ran <case> <rc> <commands>
ran() { [[ "$RC" == "$2" && "$RAN" == "$3" ]] || fail "$1: rc $RC ran '$RAN', wanted rc $2 ran '$3'"; }

test_doc_affected_safe_script() {
  local two=$'result: affected\nmodule: a (changed)\ntest: t a\ntest: t b\n'
  safe_script 0 "$two"; ran affected 0 "a b"
  safe_script 0 $'result: none\n'; ran none 0 ""
  safe_script 0 $'result: all\nwhy: unmapped file: x\ntest: t a\n'; ran all 0 full
  safe_script 0 $'result: all\ntest: t a\n' full; ran "all, failing suite" 1 full
  safe_script 0 $'result: affected\nnote: result: all\ntest: t a\n'; ran "not a whole line" 0 a
  safe_script 1 ""; ran "exit 1" 0 full
  safe_script 3 $'result: all\nnote: no usable module list\n'; ran "exit 3" 0 full
  safe_script 0 "$two" a; ran "failing test" 1 a
}

test_map_rejects_double_star() {
  printf '[a]\npaths: src/**/*.ts\ntests: none\n' >"$TMP/stars.modules"
  ! (map_parse "$TMP/stars.modules") 2>/dev/null || fail "map_parse accepted **"
}

# reach <file> <expected module and test lines>: change one file in the clone and ask the real command
reach() {
  local out got
  echo "# touched" >>"$1"
  out="$("$REPO/bin/strawhats" affected --base HEAD 2>&1)" || fail "$1: affected failed: $out"
  git checkout -q -- "$1"
  got="$(grep -E '^(module|test):' <<<"$out")"
  [[ "$got" == "$2" ]] || fail "$1: wanted < got >"$'\n'"$(diff <(echo "$2") <(echo "$got"))"
}
test_map_reaches_the_right_modules() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git diff --binary HEAD >"$TMP/wip.patch" && git clone -q "$REPO" "$TMP/reach" && cd "$TMP/reach" || fail "clone failed"
  [[ ! -s "$TMP/wip.patch" ]] || git apply --index "$TMP/wip.patch" || fail "could not copy uncommitted changes"
  git diff --cached --quiet || git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm map || fail "commit failed"

  local all="test: bash tests/cli.sh" map="test: bash tests/docs.sh map_" inst="test: bash tests/cli.sh install"
  local docs="test: bash tests/docs.sh" eta="test: bash tests/cli.sh eta_guidance" stop="test: bash tests/cli.sh stop_guard"
  local les="test: bash tests/cli.sh les" nl=$'\n'
  local cli_tests="$all$nl$map$nl$inst$nl$docs$nl$eta$nl$stop" mp="test: bash tests/map.sh"

  reach bin/strawhats "module: cli (changed)
module: hooks (uses cli)
module: install (uses cli)
module: prompts (uses cli)
module: map (uses cli)
$cli_tests
$mp"
  reach hooks/guard-git.sh "module: cli (uses hooks)
module: hooks (changed)
module: install (uses hooks)
module: prompts (uses cli)
module: map (uses cli)
$cli_tests
$mp"
  reach install.sh "module: install (changed)
$inst
$docs"
  local f
  for f in agents/nami.md skills/go/SKILL.md souls/luffy.md user-skills/strawhats/SKILL.md; do
    reach "$f" "module: install (uses prompts)
module: prompts (changed)
$inst
$docs
$eta
$stop"
  done
  reach memory/nami.md "module: cli (uses memory)
module: hooks (uses cli)
module: install (uses cli)
module: prompts (uses cli)
module: memory (changed)
module: map (uses cli)
$cli_tests
$les
$mp"
  reach README.md "module: docs (changed)
$docs"
  reach tests/cli.sh "module: cli (uses suite-cli)
module: hooks (uses suite-cli)
module: install (uses suite-cli)
module: prompts (uses suite-cli)
module: memory (uses suite-cli)
module: suite-cli (changed)
module: map (uses cli)
$cli_tests
$les
$mp"
  reach tests/docs.sh "module: cli (uses suite-docs)
module: hooks (uses cli)
module: install (uses suite-docs)
module: prompts (uses suite-docs)
module: memory (uses suite-docs)
module: docs (uses suite-docs)
module: suite-docs (changed)
module: map (uses cli)
$cli_tests
$les
$mp"
  reach CREW.md "module: cli (changed)
module: hooks (uses cli)
module: install (uses cli)
module: prompts (changed)
module: map (uses cli)
$cli_tests
$mp"
  reach lib/scan.awk "module: map (changed)
$mp"
  reach tests/map/scan.sh "module: map (uses suite-map)
module: suite-map (changed)
$mp"
  reach tests/lib.sh "module: cli (uses suite-cli)
module: hooks (uses suite-cli)
module: install (uses suite-cli)
module: prompts (uses suite-cli)
module: memory (uses suite-cli)
module: docs (uses suite-docs)
module: suite-cli (changed)
module: suite-docs (changed)
module: map (uses suite-map)
module: suite-map (changed)
$cli_tests
$les
$mp"
}

run_tests "${1:-}"
