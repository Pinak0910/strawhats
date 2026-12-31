#!/usr/bin/env bash
# Tests for bin/strawhats and hooks/guard-git.sh. Usage: bash tests/cli.sh [name-filter]
# Safe by construction: temp HOME/XDG/gitconfig, temp repos, stub claude and gh on PATH.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SH="$REPO/bin/strawhats"; GUARD="$REPO/hooks/guard-git.sh"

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

# ---------- fixtures ----------
# new_repo [slug]: temp git repo on main with a started run; cd into it; sets R, SD, CREW, START_OUT
new_repo() {
  R="$(mktemp -d "$TMP/repo.XXXXXX")"; cd "$R" || exit 1
  git init -q -b main; echo base > README.md; mkdir -p bin tests; git add -A; git commit -q -m "chore: base"
  START_OUT="$("$SH" start "${1:-demo}")" || fail "fixture: start failed"
  SD="$R/.strawhats"; CREW="$SD/wt/crew"
}
write_plan() {
  cat > "$SD/PLAN.md" <<'EOF'
# PLAN
## Slices
### Slice F (Franky)
Owns: `bin/`, `tests/`, `docs/*.md`
- build things
### Slice U (Usopp)
Owns: `README.md`
- docs
EOF
}
# transcript <file> <text...>: one JSON-encoded tool result per text, as a session transcript stores command output
transcript() { local f="$1" t; shift; for t in "$@"; do jq -nc --arg o "$t" '{type:"user",message:{content:[{type:"tool_result",content:$o}]}}'; done > "$f"; }
# commit_file <worktree> <path>: add a file and commit
commit_file() { mkdir -p "$(dirname "$1/$2")"; echo "$RANDOM" > "$1/$2"; git -C "$1" add -A; git -C "$1" commit -q -m "feat: $2"; }
# backdate <member> <minutes> [event]: shift TASKS.md rows of a member (optionally only one event) into the past
backdate() {
  awk -F'|' -v OFS='|' -v m=" $1 " -v d="$(( $2 * 60 ))" -v ev="${3:- }" \
    '$4 == m && $2 + 0 > 0 && (ev == " " || $5 == " " ev " ") { $2 = " " ($2 - d) " " } { print }' \
    "$SD/TASKS.md" > "$SD/TASKS.tmp" && mv "$SD/TASKS.tmp" "$SD/TASKS.md"
}
board_line() { printf '%s\n' "$OUT" | grep -m1 "^$1" || fail "board has no line for $1; output: $OUT"; }

# ---------- tokens: strawhats tokens + board block ----------
test_tok_cli() {
  new_repo
  run "$SH" tokens franky 300 usopp 100; assert_rc 0
  grep -qE '^\| [0-9]+ \| [^|]+ \| franky \| tokens \| n=300 \|$' "$SD/TASKS.md" || fail "no franky tokens row"
  grep -qE '\| usopp \| tokens \| n=100 \|$' "$SD/TASKS.md" || fail "no usopp tokens row"
  [[ "$(grep -c 'tokens: franky=300 usopp=100' "$SD/STATUS.md")" == 1 ]] || fail "expected one STATUS line"
  local before; before="$(cat "$SD/TASKS.md")"
  run "$SH" tokens franky 5 usopp; assert_rc 1
  run "$SH" tokens franky abc; assert_rc 1
  run "$SH" tokens franky 0; assert_rc 1
  run "$SH" tokens franky 5 luffy 5; assert_rc 1; assert_has "luffy"
  run "$SH" tokens franky 5 sanji 5; assert_rc 1
  run "$SH" tokens; assert_rc 1
  [[ "$(cat "$SD/TASKS.md")" == "$before" ]] || fail "bad input wrote rows"
}
test_tok_board() {
  new_repo
  "$SH" task start franky "build" --eta 10m --steps 2 >/dev/null
  run "$SH" board; assert_rc 0; assert_has "tokens: none recorded"; assert_has "luffy: n/a"
  "$SH" tokens franky 1 usopp 1 robin 1 >/dev/null
  run "$SH" board; assert_rc 0
  assert_has "0/2"
  printf '%s\n' "$OUT" | grep -qE '^  franky +1 +34%$' || fail "franky 34%: $OUT"
  printf '%s\n' "$OUT" | grep -qE '^  usopp +1 +33%$' || fail "usopp 33%: $OUT"
  printf '%s\n' "$OUT" | grep -qE '^  robin +1 +33%$' || fail "robin 33%: $OUT"
  printf '%s\n' "$OUT" | grep -qE '^  total +3$' || fail "total: $OUT"
  assert_has "luffy: n/a"
  "$SH" tokens franky 1199 >/dev/null     # repeat spawns add up: franky 1200
  run "$SH" board
  printf '%s\n' "$OUT" | grep -qE '^  franky +1200 +100%$' || fail "summed franky: $OUT"
}
test_tok_negative_correction() {
  new_repo
  "$SH" tokens franky 1200 usopp 800 >/dev/null
  run "$SH" tokens franky -200; assert_rc 0
  run "$SH" board
  printf '%s\n' "$OUT" | grep -qE '^  franky +1000 +56%$' || fail "corrected franky: $OUT"
  printf '%s\n' "$OUT" | grep -qE '^  usopp +800 +44%$' || fail "usopp: $OUT"
  printf '%s\n' "$OUT" | grep -qE '^  total +1800$' || fail "total: $OUT"
  run "$SH" tokens franky -0; assert_rc 1
}

# ---------- can-push ----------
# push_repo: repo whose origin has a token-bearing push URL, and a fake gh that answers $GH_OUT with exit $GH_RC.
# 'gh auth status' always succeeds: being logged in says nothing about push access.
push_repo() {
  new_repo
  git remote add origin https://example.invalid/fetch/widget.git
  PUSH_URL="https://x-token:s3cret@example.invalid/push/widget.git"
  git remote set-url --push origin "$PUSH_URL"
  local fake="$TMP/fakegh"; mkdir -p "$fake"
  cat > "$fake/gh" <<'EOF'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$CALLS"
[ "$1 $2" = "auth status" ] && exit 0
echo "gh stderr for $3" >&2
[ "$GH_PROMPT_DISABLED" = 1 ] || exit 1
[ -n "$GH_OUT" ] && echo "$GH_OUT"
exit "${GH_RC:-0}"
EOF
  # fake timeout: records the limit; TIMEOUT_HIT=1 acts as an expired one (124) without waiting
  cat > "$fake/timeout" <<'EOF'
#!/bin/sh
echo "$1" >> "$CALLS.timeout"
[ -n "$TIMEOUT_HIT" ] && exit 124
shift; exec "$@"
EOF
  chmod +x "$fake/gh" "$fake/timeout"; export PATH="$fake:$PATH" GH_OUT="" GH_RC=0 TIMEOUT_HIT=""
  : > "$CALLS"; : > "$CALLS.timeout"
}
# can_push <rc> <exact output>
can_push() { run "$SH" can-push; assert_rc "$1"; [[ "$OUT" == "$2" ]] || fail "output '$OUT', wanted '$2'"; }
test_ac1_can_push_yes() {
  push_repo; local p
  for p in ADMIN MAINTAIN WRITE; do
    GH_OUT=$p; can_push 0 "yes: the active gh account can push to origin ($p)"
  done
  cd "$CREW" || exit 1; can_push 0 "yes: the active gh account can push to origin (WRITE)"    # from a worktree
  "$SH" state aborted >/dev/null; rm -rf "$SD"; cd "$R" || exit 1                             # no run needed
  can_push 0 "yes: the active gh account can push to origin (WRITE)"; [[ ! -e "$SD" ]] || fail "created a run folder"
}
test_ac2_can_push_no_read_only_access() {
  push_repo; local p
  gh auth status || fail "fixture: fake gh auth status must succeed"
  for p in READ TRIAGE; do GH_OUT=$p; can_push 3 "no: the active gh account has only $p access to origin"; done
}
test_ac2_can_push_no_origin() {
  push_repo; git remote remove origin; GH_OUT=ADMIN
  can_push 3 "no: there is no 'origin' remote"; [[ ! -s "$CALLS" ]] || fail "gh was called: $(cat "$CALLS")"
}
# link_tools <dir>: a PATH folder with the tools can-push needs, but no gh and no timeout
link_tools() {
  local c pth
  for c in bash sh env git awk sed grep cat tr dirname basename readlink; do
    pth="$(command -v "$c")" && [[ "$pth" == /* ]] && ln -s "$pth" "$1/$c"
  done
}
test_ac2_can_push_no_gh_missing() {
  push_repo; local nb="$TMP/nogh"; mkdir -p "$nb"
  link_tools "$nb"
  PATH="$nb" command -v gh >/dev/null && fail "fixture: gh still visible"
  PATH="$nb" can_push 3 "no: gh is not installed"
}
test_ac3_can_push_unknown() {
  push_repo; local u="unknown: gh could not tell whether you can push to origin (check: gh auth status)" v
  GH_RC=1; can_push 4 "$u"
  GH_OUT=ADMIN; can_push 4 "$u"                            # a failing gh is never trusted
  GH_RC=0
  for v in "" NONE null write; do GH_OUT="$v"; can_push 4 "$u"; done
}
test_ac3_can_push_gh_time_limit() {
  push_repo; GH_OUT=ADMIN
  can_push 0 "yes: the active gh account can push to origin (ADMIN)"
  [[ "$(cat "$CALLS.timeout")" == 15 ]] || fail "gh not limited to 15s: $(cat "$CALLS.timeout")"
  TIMEOUT_HIT=1 can_push 4 "unknown: gh could not tell whether you can push to origin (check: gh auth status)"
}
test_ac3_can_push_without_timeout_command() {
  push_repo; GH_OUT=ADMIN; local nb="$TMP/notimeout"; mkdir -p "$nb"
  link_tools "$nb"; ln -s "$TMP/fakegh/gh" "$nb/gh"
  PATH="$nb" command -v timeout >/dev/null && fail "fixture: timeout still visible"
  PATH="$nb" can_push 0 "yes: the active gh account can push to origin (ADMIN)"
}
test_ac1_can_push_submodule_uses_its_own_origin() {
  push_repo; GH_OUT=ADMIN
  git -c protocol.file.allow=always submodule add -q "$R" sub 2>/dev/null || fail "fixture: submodule add"
  cd sub || exit 1
  git remote set-url origin https://example.invalid/sub/gadget.git
  can_push 0 "yes: the active gh account can push to origin (ADMIN)"
  [[ "$(cat "$CALLS")" == "gh repo view https://example.invalid/sub/gadget.git "* ]] || fail "asked about: $(cat "$CALLS")"
}
test_ac3_can_push_takes_no_arguments() {
  push_repo; GH_OUT=ADMIN; local a
  for a in upstream --help ""; do
    run "$SH" can-push "$a"; assert_rc 1; assert_has "can-push takes no arguments"; assert_lacks "yes:"
  done
  [[ ! -s "$CALLS" ]] || fail "gh was called: $(cat "$CALLS")"
}
test_ac3_can_push_outside_git_dies() {
  push_repo; local d; d="$(mktemp -d "$TMP/plain.XXXXXX")"; cd "$d" || exit 1
  RC=0; OUT="$("$SH" can-push 2>"$d.err")" || RC=$?; assert_rc 1
  [[ -z "$OUT" ]] || fail "stdout not empty: $OUT"
  file_has "$d.err" "not inside a git repository"; [[ ! -s "$CALLS" ]] || fail "gh was called"
}
test_ac4_can_push_read_only_and_url_not_shown() {
  push_repo; local before after v
  snap() { git rev-parse HEAD; git symbolic-ref HEAD; git for-each-ref; git status --porcelain --ignored; cat .git/config; find .strawhats -type f -not -path '*/wt/*' -exec cksum {} + | sort; }
  before="$(snap)"
  for v in "ADMIN 0" "READ 0" " 1"; do
    GH_OUT="${v% *}" GH_RC="${v#* }" run "$SH" can-push
    assert_lacks "example.invalid"; assert_lacks "s3cret"; assert_lacks "gh stderr"
  done
  after="$(snap)"; [[ "$before" == "$after" ]] || fail "repo changed"
  [[ "$(sort -u "$CALLS")" == "gh repo view $PUSH_URL --json viewerPermission -q .viewerPermission" ]] || fail "gh calls: $(cat "$CALLS")"
  [[ "$(wc -l < "$CALLS")" == 3 ]] || fail "expected 3 gh calls"
}

# ---------- ETA guidance ----------
test_ac8_eta_guidance_in_agents_and_soul() {
  local s="Set the ETA for the whole task from recent actual times in .strawhats/lessons.md; a single scoped phase is usually 1-3m, and most whole tasks finish within 5m." m
  for m in brook chopper franky nami robin usopp zoro; do
    grep -F 'strawhats task start' "$REPO/agents/$m.md" | grep -qF -- "$s" || fail "agents/$m.md: no ETA sentence on the task start line"
  done
  file_has "$REPO/souls/luffy.md" "$s"
}
test_ac8_eta_guidance_cli_examples() {
  new_repo
  run "$SH" task start franky "job"; assert_rc 1; assert_has "e.g. --eta 3m"; assert_lacks "20m"
  run "$SH" task start franky "job" --eta soon; assert_rc 1; assert_has "like 3m"; assert_lacks "20m"
}

# ---------- AC-2: headless go ----------
test_ac2_go_uses_medium_effort_and_opus() {
  new_repo; "$SH" state aborted >/dev/null; : > "$CALLS"
  run "$SH" go "do the thing"; assert_rc 0
  file_has "$CALLS" "claude -p /strawhats:go do the thing"
  file_has "$CALLS" "--effort medium"
  file_has "$CALLS" "--model opus"
}
test_ac2_go_effort_override_and_quoted_requirement() {
  new_repo; "$SH" state aborted >/dev/null; : > "$CALLS"
  STRAWHATS_EFFORT=high run "$SH" "do another thing"; assert_rc 0
  file_has "$CALLS" "--effort high"
  file_has "$CALLS" "/strawhats:go do another thing"
}

# ---------- AC-3: protected branches ----------
test_ac3_is_protected_defaults() {
  new_repo
  local b; for b in main master dev develop qa test demo refs/heads/dev +main; do
    run "$SH" is-protected "$b"; assert_rc 0
  done
  run "$SH" is-protected feature/x; assert_rc 1
  run "$SH" is-protected strawhats/demo; assert_rc 1
}
test_ac3_is_protected_env_overrides_defaults() {
  new_repo
  STRAWHATS_PROTECTED="release/* hotfix,prod" run "$SH" is-protected release/1.0; assert_rc 0
  STRAWHATS_PROTECTED="release/* hotfix,prod" run "$SH" is-protected prod; assert_rc 0
  STRAWHATS_PROTECTED="release/* hotfix,prod" run "$SH" is-protected dev; assert_rc 1
  STRAWHATS_PROTECTED="release/* hotfix,prod" run "$SH" is-protected main; assert_rc 0   # the run base is always protected
}
test_ac3_start_refuses_protected_and_keeps_previous_run() {
  new_repo; "$SH" state aborted >/dev/null
  run "$SH" start other --branch dev; assert_rc_ne 0; assert_has "refusing: 'dev' is protected"
  [[ "$(cat "$SD/SLUG")" == demo ]] || fail "previous SLUG was archived"
  [[ -f "$SD/STATUS.md" ]] || fail "previous STATUS.md was archived"
  [[ -z "$(ls "$SD/runs")" ]] || fail "runs/ got an archive despite the refusal"
  run "$SH" start other --branch main; assert_rc_ne 0; assert_has "refusing: 'main' is protected"
  git branch trunk
  run "$SH" start other --base trunk --branch trunk; assert_rc_ne 0; assert_has "refusing: 'trunk' is protected"
  [[ "$(cat "$SD/SLUG")" == demo ]] || fail "previous SLUG was archived after base refusal"
}
test_ac3_run_base_is_protected() {
  new_repo; "$SH" state aborted >/dev/null; git branch trunk
  "$SH" start second --base trunk >/dev/null || fail "start with base failed"
  run "$SH" is-protected trunk; assert_rc 0
  run "$SH" is-protected strawhats/second; assert_rc 1
}
test_ac3_merge_and_pr_refuse_protected_target() {
  new_repo
  local b; for b in main master develop; do
    echo "$b" > "$SD/BRANCH"
    run "$SH" merge franky; assert_rc_ne 0; assert_has "refusing: '$b' is protected"
    run "$SH" pr; assert_rc_ne 0; assert_has "refusing: '$b' is protected"
  done
  echo strawhats/demo > "$SD/BRANCH"
  echo strawhats/demo > "$SD/BASE"; run "$SH" pr; assert_rc_ne 0; assert_has "refusing: 'strawhats/demo' is protected"
  echo main > "$SD/BASE"
  STRAWHATS_PROTECTED="strawhats/*" run "$SH" merge franky; assert_rc_ne 0; assert_has "refusing: 'strawhats/demo' is protected"
  STRAWHATS_PROTECTED="strawhats/*" run "$SH" pr; assert_rc_ne 0; assert_has "refusing: 'strawhats/demo' is protected"
}
test_ac3_member_merge_into_crew_branch_allowed() {
  new_repo
  local wt; wt="$("$SH" worktree franky)"; commit_file "$wt" bin/new.sh
  run "$SH" merge franky; assert_rc 0; assert_has "merged"
  [[ -f "$CREW/bin/new.sh" ]] || fail "slice not merged into the crew branch"
  file_has "$SD/STATUS.md" "**franky**: merged"
}
test_ac3_pr_with_normal_branch_passes_guard() {
  new_repo
  run "$SH" pr; assert_rc_ne 0; assert_lacks "protected"; assert_has "no 'origin' remote"
}
test_ac3_auto_merge_switch_is_reserved() {
  new_repo
  local wt; wt="$("$SH" worktree franky)"; commit_file "$wt" bin/a.sh
  STRAWHATS_AUTO_MERGE=1 run "$SH" merge franky; assert_rc 0
  assert_has "auto-merge is reserved and not implemented; nothing was auto-merged"
  STRAWHATS_AUTO_MERGE=1 run "$SH" pr; assert_has "auto-merge is reserved"
  STRAWHATS_AUTO_MERGE=off run "$SH" pr; assert_lacks "auto-merge is reserved"
}

# ---------- AC-4: task start / tick / done ----------
test_ac4_task_lifecycle_writes_rows_and_status() {
  new_repo
  run "$SH" task start franky "build a|b" --eta 20m --steps 3; assert_rc 0
  file_has "$SD/TASKS.md" "| epoch | time | member | event | detail |"
  file_has "$SD/TASKS.md" "| franky | start | eta=20m steps=3 job=build a/b |"
  run "$SH" task tick franky "AC-2: headless|medium"; assert_rc 0
  file_has "$SD/TASKS.md" "| franky | tick | AC-2: headless/medium |"
  run "$SH" task tick franky "AC-3: guard" --eta 25m; assert_rc 0
  file_has "$SD/TASKS.md" "| franky | tick | eta=25m AC-3: guard |"
  run "$SH" task done franky; assert_rc 0
  file_has "$SD/TASKS.md" "| franky | done | actual=0m est=25m |"
  grep -qE '^\| [0-9]{10} \| [0-9-]{10} [0-9:]{8} \| franky \| start \|' "$SD/TASKS.md" || fail "row lacks epoch/timestamp"
  file_has "$SD/STATUS.md" "**franky**: task start"
  file_has "$SD/STATUS.md" "AC-2: headless/medium"
  file_has "$SD/STATUS.md" "**franky**: task done"
}
test_ac4_tick_beyond_steps_refused() {
  new_repo
  "$SH" task start usopp "docs" --eta 10m --steps 2 >/dev/null
  run "$SH" task tick usopp "AC-1: a"; assert_rc 0
  run "$SH" task tick usopp "AC-2: b"; assert_rc 0
  run "$SH" task tick usopp "AC-3: c"; assert_rc_ne 0; assert_has "tick refused"
  [[ "$(grep -c '| usopp | tick |' "$SD/TASKS.md")" == 2 ]] || fail "refused tick was still written"
}
test_ac4_done_records_actual_vs_estimate() {
  new_repo
  "$SH" task start usopp "docs" --eta 30m >/dev/null
  backdate usopp 60
  run "$SH" task done usopp; assert_rc 0
  file_has "$SD/TASKS.md" "| usopp | done | actual=60m est=30m |"
}
test_ac4_task_errors() {
  new_repo
  run "$SH" task tick franky "AC-1: x"; assert_rc_ne 0; assert_has "no active task"
  run "$SH" task done franky; assert_rc_ne 0; assert_has "no active task"
  run "$SH" task start franky "x"; assert_rc_ne 0; assert_has "--eta"
  run "$SH" task start franky "x" --eta soon; assert_rc_ne 0
  run "$SH" task start nobody "x" --eta 5m; assert_rc_ne 0; assert_has "unknown member"
  run "$SH" task wiggle franky; assert_rc_ne 0
  "$SH" task start franky "x" --eta 5m >/dev/null; "$SH" task done franky >/dev/null
  run "$SH" task tick franky "AC-1: late"; assert_rc_ne 0; assert_has "no active task"
}

# ---------- AC-5: say ----------
test_ac5_say_appends_signed_timestamped_entry() {
  new_repo
  run "$SH" say franky usopp "I propose a plan"; assert_rc 0
  file_has "$SD/DISCUSSION.md" "**Franky → Usopp**"
  file_has "$SD/DISCUSSION.md" "I propose a plan"
  file_has "$SD/DISCUSSION.md" "— Franky"
  grep -qE '^\*\*Franky → Usopp\*\* `[0-9-]{10} [0-9:]{8}`$' "$SD/DISCUSSION.md" || fail "header lacks a timestamp"
}
test_ac5_say_limits_lines_to_ten() {
  new_repo
  local ten eleven; ten="$(seq 1 10 | sed 's/^/line /')"; eleven="$(seq 1 11 | sed 's/^/line /')"
  run "$SH" say zoro luffy "$ten"; assert_rc 0
  local before; before="$(cksum < "$SD/DISCUSSION.md")"
  run "$SH" say zoro luffy "$eleven"; assert_rc_ne 0; assert_has "write it to a file and pass the path"
  [[ "$(cksum < "$SD/DISCUSSION.md")" == "$before" ]] || fail "DISCUSSION.md changed on a refused message"
}
test_ac5_say_validates_members_and_message() {
  new_repo
  local before; before="$(cksum < "$SD/DISCUSSION.md")"
  run "$SH" say nobody luffy "hi"; assert_rc_ne 0; assert_has "unknown member"
  run "$SH" say franky nobody "hi"; assert_rc_ne 0; assert_has "unknown member"
  run "$SH" say franky luffy ""; assert_rc_ne 0
  [[ "$(cksum < "$SD/DISCUSSION.md")" == "$before" ]] || fail "DISCUSSION.md changed on a refused message"
}

# ---------- brief ----------
brief_repo() {
  new_repo
  cat > "$SD/PLAN.md" <<'EOF'
# PLAN
## Approach
shared-approach
## Slices
### Slice F (Franky): build
Owns: `bin/`
franky-work
```
# comment in a fence
### Slice U (Usopp) quoted in a fence
franky-fence
```
### Slice U (Usopp)
Owns: `README.md`
usopp-work
```
## fenced heading
usopp-fence
```
### Contracts
shared-contract
## Acceptance checklist
- AC-1: shared-ac
EOF
}
test_brief_cuts_only_the_other_slice() {
  brief_repo
  run "$SH" brief franky; assert_rc 0
  local w; for w in shared-approach franky-work franky-fence shared-contract shared-ac 'Owns: `README.md`' "not your slice: cut"; do assert_has "$w"; done
  assert_lacks usopp-work; assert_lacks usopp-fence
  run "$SH" brief usopp; assert_has usopp-work; assert_has usopp-fence; assert_has shared-contract; assert_lacks franky-work; assert_lacks franky-fence
  run "$SH" brief franky --full; assert_has usopp-work; assert_has franky-work
  local m; for m in zoro robin chopper; do run "$SH" brief "$m"; assert_has usopp-work; assert_has franky-work; done   # no slice of their own: all of it
}
test_brief_talk_reaches_the_right_members() {
  brief_repo
  "$SH" say zoro franky "to-franky"; "$SH" say franky usopp "from-franky"; "$SH" say luffy all "to-all"
  "$SH" say zoro usopp "to-usopp"; "$SH" say luffy usopp $'DECISION (Luffy): said-decision\nsecond-line'
  printf '\nDECISION (Luffy): hand-decision\n(a) hand-detail\n— Luffy\n' >> "$SD/DISCUSSION.md"
  "$SH" say usopp zoro "last-other"
  run "$SH" brief franky; assert_rc 0
  local w; for w in to-franky from-franky to-all said-decision second-line hand-decision hand-detail "(2 entries between others not shown)"; do assert_has "$w"; done
  assert_lacks to-usopp; assert_lacks last-other
  run "$SH" brief robin; assert_lacks from-franky; assert_lacks said-decision; assert_lacks to-all; assert_has "judge the code"
}
test_brief_keeps_every_charter_rule() {
  brief_repo; run "$SH" brief nami; assert_rc 0
  local h line; for h in "## Talk format" "## Decision rules" "## Non-negotiables" "## Memory and evolution"; do
    while IFS= read -r line; do [[ -z "$line" ]] || assert_has "$line"; done < <(awk -v h="$h" '/^## / { on = (index($0, h) == 1) } on' "$REPO/CREW.md")
  done
  assert_lacks "## Rituals"; assert_lacks shared-approach
  # a renamed heading gives the whole charter, never fewer rules
  mkdir "$TMP/home2"; sed 's/^## Non-negotiables/## Hard rules/' "$REPO/CREW.md" > "$TMP/home2/CREW.md"
  STRAWHATS_HOME="$TMP/home2" run "$SH" brief nami; assert_rc 0; assert_has "## Hard rules"; assert_has "## Rituals"
}
test_brief_lessons_are_newest_and_counted() {
  brief_repo; export STRAWHATS_LESSONS_DIR="$TMP/brief-lessons"
  local i; for i in 1 2 3 4 5 6 7; do echo "les-$i" | "$SH" learn franky >/dev/null; done
  { echo "- est/actual: eta-line"; for i in 1 2 3 4 5 6; do echo "- proj-$i"; done; } > "$SD/lessons.md"
  run "$SH" brief franky; assert_has les-3; assert_has les-7; assert_lacks les-2; assert_has "older not shown: strawhats lessons franky"
  assert_has eta-line; assert_has proj-2; assert_lacks proj-1; assert_has "(1 older not shown: "
  STRAWHATS_BRIEF_LESSONS=1 run "$SH" brief franky; assert_has les-7; assert_lacks les-6
}
# plan_has_all: a dev's brief that could not be cut safely holds everything and says so
plan_has_all() {
  run "$SH" brief usopp; assert_rc 0; assert_has "(plan not cut: "
  local w; for w in usopp-work shared-contract shared-ac franky-work; do assert_has "$w"; done
  assert_lacks "not your slice: cut"
}
# two_slices <line in F> <line in U> [extra tail]
two_slices() {
  printf '# PLAN\n## Slices\n### Slice F (Franky)\nfranky-work\n%s\n### Slice U (Usopp)\nusopp-work\n%s\n### Interface\nshared-contract\n## Acceptance checklist\n- AC-1: shared-ac\n' "$1" "$2" > "$SD/PLAN.md"
}
test_brief_unclosed_fence_in_the_other_slice() { brief_repo; two_slices '```' 'x'; plan_has_all; }
test_brief_unclosed_fence_one_stray_in_each_slice() { brief_repo; two_slices '```' '```'; plan_has_all; }
test_brief_unclosed_fence_strays_hiding_the_checklist() {
  brief_repo
  printf '### Slice U (Usopp)\nusopp-work\n### Slice F (Franky)\nfranky-work\n```\n## Acceptance checklist\n- AC-1: shared-ac\n```\n### Interface\nshared-contract\n' > "$SD/PLAN.md"
  plan_has_all
}
test_brief_unclosed_fence_strays_hiding_the_interface() {
  brief_repo
  printf '### Slice U (Usopp)\nusopp-work\n### Slice F (Franky)\nfranky-work\n```\n### Interface\nshared-contract\n```\n## Acceptance checklist\n- AC-1: shared-ac\n' > "$SD/PLAN.md"
  plan_has_all
}
test_brief_balanced_fences_are_still_cut() {
  brief_repo
  local f
  for f in $'~~~\n```\n~~~' $'````\n```\n````' $'```inline``` text' $'```sh\nls\n```' 'no-fence'; do
    two_slices "$f"$'\nfranky-secret' 'x'
    run "$SH" brief usopp; assert_has "not your slice: cut"; assert_has shared-ac; assert_has shared-contract
    assert_lacks franky-secret; assert_lacks "plan not cut"
  done
}
test_brief_lessons_dropped_lines_are_counted_with_the_file() {
  brief_repo; export STRAWHATS_LESSONS_DIR="$TMP/brief-drop"
  printf 'plain-one\n## heading-two\n1. numbered-three\n' > "$SD/lessons.md"
  run "$SH" brief franky; assert_rc 0; assert_has "(3 other lines not shown: $SD/lessons.md)"
  printf 'plain-one\n* star-lesson\n' > "$SD/lessons.md"
  run "$SH" brief franky; assert_has "* star-lesson"; assert_has "(1 other lines not shown: $SD/lessons.md)"
  mkdir -p "$STRAWHATS_LESSONS_DIR"; printf '## local-head\n- local-one\n' > "$STRAWHATS_LESSONS_DIR/franky.md"
  run "$SH" brief franky; assert_has "(1 other lines not shown: strawhats lessons franky)"
}
test_brief_lessons_normal_journal_drops_nothing() {
  brief_repo; export STRAWHATS_LESSONS_DIR="$TMP/brief-clean"
  local m; for m in nami franky usopp robin zoro brook rayleigh chopper; do
    run "$SH" brief "$m"; assert_rc 0; assert_lacks "other lines not shown"
    echo "les-local" | "$SH" learn "$m" >/dev/null
    run "$SH" brief "$m"; assert_has les-local; assert_lacks "other lines not shown"
  done
}
# Franky 1: a dropped lesson must not take uncounted text with it
test_brief_lessons_text_under_an_unprinted_lesson_is_counted() {
  brief_repo
  { printf -- '- a1\n  indented-a1\n## head\nplain\n1. numbered\n'; printf -- '- a%s\n' 2 3 4 5 6 7; } > "$SD/lessons.md"
  run "$SH" brief franky; assert_rc 0; assert_lacks "- a2"; assert_has "- a3"
  assert_has "(2 older not shown: $SD/lessons.md)"; assert_has "(3 other lines not shown: $SD/lessons.md)"
}
# Franky 2: only "### Slice" headings are slices
test_brief_unclosed_fence_name_in_a_non_slice_heading() {
  brief_repo; two_slices '```' '```'
  sed -i 's/^## Slices$/### Notes (Usopp)\n## Slices/' "$SD/PLAN.md"
  plan_has_all
}
test_brief_non_slice_heading_with_a_name_is_not_cut() {
  brief_repo; two_slices 'x' 'x'
  sed -i 's/^### Interface$/### Interface (Franky)/' "$SD/PLAN.md"
  run "$SH" brief usopp; assert_rc 0; assert_has shared-contract; assert_has usopp-work; assert_lacks franky-work
}
# Franky 3: a backslash in the project path is not an escape
test_brief_prints_paths_with_backslashes_unchanged() {
  local TMP="$TMP/"'a\nb'; mkdir -p "$TMP"
  brief_repo; printf 'plain-one\n' > "$SD/lessons.md"; "$SH" say zoro usopp "hidden-one"
  run "$SH" brief franky; assert_rc 0
  assert_has "(1 other lines not shown: $SD/lessons.md)"; assert_has "(1 entries between others not shown) all: $SD/DISCUSSION.md"
}
test_brief_talk_shows_every_decision_and_hand_text() {
  brief_repo
  "$SH" say zoro usopp "hidden-one"
  printf '\nunsigned-note\n\n**DECISION (Luffy):** bold-decision\n\n- DECISION: bullet-decision\n\n## Huddle outcome\nhuddle-text\n\n## Later\nlater-text\n' >> "$SD/DISCUSSION.md"
  "$SH" say luffy usopp $'**DECISION (Luffy):** said-bold'
  "$SH" say luffy usopp $'- DECISION: said-bullet'
  "$SH" say usopp zoro "hidden-two"
  printf '\nafter-hidden-note\n' >> "$SD/DISCUSSION.md"
  # only the exact template lines are skipped, not hand text that starts like them
  printf '\n# Discussion about auth\n\nProposals, critiques and decisions. Also keep v1.\n' >> "$SD/DISCUSSION.md"
  run "$SH" brief franky; assert_rc 0
  assert_has "# Discussion about auth"; assert_has "Proposals, critiques and decisions. Also keep v1."
  assert_lacks "# Discussion — "; assert_lacks "Newest at the bottom."
  local w; for w in unsigned-note bold-decision bullet-decision "## Huddle outcome" huddle-text later-text said-bold said-bullet after-hidden-note \
    "(2 entries between others not shown) all: $SD/DISCUSSION.md"; do assert_has "$w"; done
  assert_lacks hidden-one; assert_lacks hidden-two
  # an entry that never got its signature may hold hand-written text: show it
  printf '\n**Zoro → Usopp** `2026-01-01 00:00:00`\n\nunsigned-entry\n\n## Later\nswallowed-text\n' >> "$SD/DISCUSSION.md"
  run "$SH" brief franky; assert_has unsigned-entry; assert_has swallowed-text
}
test_brief_names_left_out_charter_sections_and_full() {
  brief_repo; run "$SH" brief franky; assert_rc 0; assert_has "read it with: strawhats brief franky --full"
  local head h n=0; head="$(grep -m1 '^# Charter rules' <<< "$OUT")"
  [[ "$head" == *"$REPO/CREW.md"* ]] || fail "no CREW.md path: $head"
  while IFS= read -r h; do
    case "$h" in "Talk format"*|"Decision rules"*|"Non-negotiables"*|"Memory and evolution"*) [[ "$head" != *"$h"* ]] || fail "kept section listed: $h";;
      *) n=$((n + 1)); [[ "$head" == *"$h"* ]] || fail "left-out section not named: $h in $head";; esac
  done < <(sed -n 's/^## //p' "$REPO/CREW.md")
  (( n > 0 )) || fail "no left-out headings read from CREW.md"
}
test_brief_is_smaller_than_the_files_it_replaces() {
  brief_repo; export STRAWHATS_LESSONS_DIR="$TMP/brief-size"
  local m before after stage
  rm "$SD/PLAN.md"
  for stage in fresh filled; do
    if [[ "$stage" == filled ]]; then
      write_plan; "$SH" say zoro franky "a message"; "$SH" say luffy all "DECISION (Luffy): go"
      echo "- proj-lesson" >> "$SD/lessons.md"
      for m in nami franky usopp robin zoro brook rayleigh chopper; do echo "local lesson" | "$SH" learn "$m" >/dev/null; done
    fi
    for m in nami franky usopp robin zoro brook rayleigh chopper; do
      before=$({ cat "$REPO/CREW.md"; "$SH" lessons "$m"; cat "$SD/lessons.md" "$SD/DISCUSSION.md"; [[ ! -f "$SD/PLAN.md" ]] || cat "$SD/PLAN.md"; } | wc -c)
      after=$("$SH" brief "$m" | wc -c)
      (( after > 0 && after < before )) || fail "$stage $m: brief $after bytes, files $before"
    done
  done
}
test_brief_without_active_run_shows_no_old_plan() {
  brief_repo; "$SH" say luffy all "old-message"; echo "- old-lesson" > "$SD/lessons.md"
  local state
  for state in done-local pr-opened stale; do
    case "$state" in
      done-local) "$SH" state done-local;;
      pr-opened) printf 'pr-opened\nurl\n' > "$SD/STATE";;
      stale) printf 'running\n\n' > "$SD/STATE"; touch -t 202001010000 "$SD/STATUS.md"; state="running, stale";;
    esac
    run "$SH" brief brook; assert_rc 0; assert_has "no active run here: last run $state"; assert_has "## Non-negotiables"
    local w; for w in "$SD/PLAN.md" "$SD/DISCUSSION.md" "$SD/lessons.md"; do assert_has "$w"; done
    for w in shared-approach old-message old-lesson; do assert_lacks "$w"; done
    run "$SH" brief robin; assert_has "$SD/PLAN.md"; assert_lacks "$SD/DISCUSSION.md"
  done
  mkdir "$TMP/nogit"; cd "$TMP/nogit"; run "$SH" brief franky; assert_rc 0; assert_has "no active run here"; assert_lacks "last run"
}
test_brief_is_read_only_and_checks_arguments() {
  brief_repo; cd "$CREW"
  local before; before="$(cat "$SD"/*.md "$SD/STATE" | cksum)"
  run "$SH" brief franky; assert_rc 0; assert_has franky-work
  [[ "$(cat "$SD"/*.md "$SD/STATE" | cksum)" == "$before" ]] || fail "brief changed a run file"
  run "$SH" brief; assert_rc_ne 0; run "$SH" brief nobody; assert_rc_ne 0; assert_has "unknown member"
  run "$SH" brief franky --all; assert_rc_ne 0; assert_has "usage"; run "$SH" brief luffy; assert_rc_ne 0; assert_has "in full"
  rm "$SD/PLAN.md"; run "$SH" brief zoro; assert_rc 0; assert_has "not written yet"
}

# ---------- rayleigh ----------
test_rayleigh_is_a_member_with_a_short_brief() {
  brief_repo
  run "$SH" tokens rayleigh 1200; assert_rc 0; run "$SH" board; assert_has rayleigh
  run "$SH" lessons rayleigh; assert_rc 0; assert_has "Rayleigh's journal"
  run "$SH" brief rayleigh; assert_rc 0; assert_has "## Non-negotiables"; assert_lacks shared-approach
}
test_rayleigh_lesson_is_archived_by_the_next_run() {
  new_repo first; echo "my lesson" > "$SD/LEARN.md"; "$SH" state done-local
  "$SH" start second >/dev/null || fail "second start failed"
  [[ ! -f "$SD/LEARN.md" ]] || fail "LEARN.md left in the live run folder"
  file_has "$(echo "$SD"/runs/*-first)/LEARN.md" "my lesson"
}

# ---------- AC-6: board ----------
test_ac6_board_bars_overdue_and_stalled() {
  new_repo
  "$SH" task start franky "build" --eta 10m --steps 4 >/dev/null
  "$SH" task tick franky "AC-2: a" >/dev/null; "$SH" task tick franky "AC-3: b" >/dev/null
  backdate franky 30 start                      # overdue (30 > 10) but ticked just now: not stalled
  "$SH" task start usopp "docs" --eta 60m --steps 2 >/dev/null
  backdate usopp 10                             # not overdue (10 < 60) but silent for 10 > 5 min: stalled
  "$SH" task start robin "gate" --eta 20m >/dev/null   # fresh: neither
  local i; for i in 1 2 3 4 5 6 7; do "$SH" log luffy "marker-$i" >/dev/null; done
  run "$SH" board; assert_rc 0
  local l
  l="$(board_line franky)"; [[ "$l" == *"2/4"* && "$l" == *"##"* ]] || fail "franky bar: $l"
  [[ "$l" == *"⚠️"* ]] || fail "franky not flagged overdue: $l"
  [[ "$l" != *"💤"* ]] || fail "franky wrongly stalled: $l"
  l="$(board_line usopp)"; [[ "$l" == *"0/2"* ]] || fail "usopp steps: $l"
  [[ "$l" == *"💤"* ]] || fail "usopp not stalled: $l"
  [[ "$l" != *"⚠️"* ]] || fail "usopp wrongly overdue: $l"
  l="$(board_line robin)"; [[ "$l" != *"⚠️"* && "$l" != *"💤"* ]] || fail "robin flagged: $l"
  assert_has "demo"; assert_has "running"
  assert_has "marker-7"; assert_has "marker-3"; assert_lacks "marker-2"
}
test_ac6_board_stall_threshold_env_and_done_members() {
  new_repo
  "$SH" task start usopp "docs" --eta 60m >/dev/null; backdate usopp 10
  STRAWHATS_STALL_MIN=30 run "$SH" board; assert_rc 0
  [[ "$(board_line usopp)" != *"💤"* ]] || fail "stalled despite STRAWHATS_STALL_MIN=30"
  "$SH" task start franky "build" --eta 5m --steps 2 >/dev/null; backdate franky 30
  "$SH" task tick franky "AC-2: x" >/dev/null; "$SH" task done franky >/dev/null
  run "$SH" board; assert_rc 0
  local l; l="$(board_line franky)"
  [[ "$l" == *"done"* && "$l" != *"⚠️"* && "$l" != *"💤"* ]] || fail "done member shown as active: $l"
}
test_ac6_board_without_tasks() {
  new_repo
  run "$SH" board; assert_rc 0; assert_has "no tasks"
}
test_ac6_board_watch_exits_cleanly_on_sigint() {
  new_repo
  "$SH" task start franky "build" --eta 10m --steps 2 >/dev/null
  STRAWHATS_BOARD_INTERVAL=1 run timeout --preserve-status -s INT 2 "$SH" board --watch
  assert_rc 0; assert_has "franky"
}

# ---------- AC-7: scope ----------
test_ac7_scope_flags_off_slice_file() {
  new_repo; write_plan
  local wt; wt="$("$SH" worktree franky)"
  commit_file "$wt" bin/ok.sh; commit_file "$wt" docs/guide.md; commit_file "$wt" README.md
  run "$SH" scope franky; assert_rc 2
  assert_has "OFF-SLICE: README.md"; assert_lacks "OFF-SLICE: bin/ok.sh"; assert_lacks "OFF-SLICE: docs/guide.md"
}
test_ac7_scope_passes_clean_branch() {
  new_repo; write_plan
  local wt; wt="$("$SH" worktree franky)"
  commit_file "$wt" bin/ok.sh; commit_file "$wt" tests/t.sh
  run "$SH" scope franky; assert_rc 0; assert_has "scope ok"
}
test_ac7_scope_ignores_commits_already_on_crew_branch() {
  new_repo
  cat > "$SD/PLAN.md" <<'EOF'
### Slice C (Chopper)
Owns: `tests/repro/`
EOF
  commit_file "$CREW" src/earlier.sh          # on the crew branch before Chopper branches
  local wt; wt="$("$SH" worktree chopper)"
  commit_file "$wt" tests/repro/bug.sh
  run "$SH" scope chopper; assert_rc 0; assert_has "scope ok"
  commit_file "$wt" src/fix.sh
  run "$SH" scope chopper; assert_rc 2; assert_has "OFF-SLICE: src/fix.sh"; assert_lacks "earlier.sh"
}
test_ac7_scope_ignores_other_slice_synced_in() {
  new_repo; write_plan
  local fw uw; fw="$("$SH" worktree franky)"; uw="$("$SH" worktree usopp)"
  commit_file "$fw" bin/f.sh; commit_file "$uw" README.md
  "$SH" merge usopp >/dev/null || fail "usopp merge failed"
  "$SH" worktree franky >/dev/null           # syncs the crew branch (holding README.md) into franky's branch
  [[ -f "$fw/README.md" ]] || fail "fixture: sync did not bring README.md"
  run "$SH" scope franky; assert_rc 0; assert_has "scope ok"
}
test_ac7_scope_needs_owns_line() {
  new_repo; write_plan
  "$SH" worktree chopper >/dev/null            # PLAN.md has no Chopper section
  run "$SH" scope chopper; assert_rc 1; assert_has "no Owns found for chopper"
  printf '### Slice U (Usopp)\nno owns line here\n' > "$SD/PLAN.md"
  "$SH" worktree usopp >/dev/null
  run "$SH" scope usopp; assert_rc 1; assert_has "no Owns found for usopp"
}
test_ac7_scope_refuses_non_dev() {
  new_repo; write_plan
  run "$SH" scope brook; assert_rc_ne 0; assert_has "scope applies to devs and chopper only"
}

# ---------- AC-8: archive ----------
test_ac8_new_start_archives_tasks() {
  new_repo first
  "$SH" task start franky "build" --eta 5m >/dev/null
  "$SH" state aborted >/dev/null
  "$SH" start second >/dev/null || fail "second start failed"
  local arc; arc="$(ls -d "$SD"/runs/*-first)"
  [[ -f "$arc/TASKS.md" ]] || fail "TASKS.md not archived into runs/*-first"
  file_has "$arc/TASKS.md" "job=build"
  [[ ! -f "$SD/TASKS.md" ]] || fail "TASKS.md left in the live run folder"
}

# ---------- AC-9: help ----------
test_ac9_help_lists_new_commands() {
  run "$SH" --help; assert_rc 0
  local c; for c in "task start" "task tick" "task done" "say" "brief" "board" "scope" "is-protected" "can-push"; do
    printf '%s\n' "$OUT" | grep -qE "^ *strawhats $c" || fail "--help does not list 'strawhats $c'"
  done
  assert_lacks "set -euo pipefail"
}

# ---------- AC-15: unknown commands and nested runs ----------
test_ac15_unknown_command_never_calls_claude() {
  new_repo; : > "$CALLS"
  run "$SH" tsk; assert_rc_ne 0; assert_has "unknown command: tsk"
  run "$SH" task; assert_rc_ne 0
  [[ ! -s "$CALLS" ]] || fail "claude was called: $(cat "$CALLS")"
}
test_ac15_nested_run_refused() {
  new_repo; : > "$CALLS"
  STRAWHATS_HEADLESS=1 run "$SH" go "x"; assert_rc_ne 0; assert_has "nested run refused"
  STRAWHATS_HEADLESS=1 run "$SH" "two words"; assert_rc_ne 0; assert_has "nested run refused"
  [[ ! -s "$CALLS" ]] || fail "claude was called: $(cat "$CALLS")"
}

# ---------- AC-16: guard-git hook ----------
# hook <command> [cwd]: feed PreToolUse JSON to the hook; sets OUT/RC
hook() {
  local json; json="$(jq -nc --arg c "$1" --arg d "${2:-$PWD}" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}')"
  OUT="$("$GUARD" <<<"$json" 2>&1)"; RC=$?
}
assert_denied()  { hook "$@"; [[ "$RC" == 2 ]] || fail "hook allowed '$1' (rc=$RC): $OUT"; }
assert_allowed() { hook "$@"; [[ "$RC" == 0 ]] || fail "hook denied '$1' (rc=$RC): $OUT"; }

test_ac16_hook_denies_protected_pushes_and_pr_merge() {
  new_repo
  assert_denied "git push origin HEAD:main"
  [[ "$OUT" == *main* ]] || fail "deny reason does not name the branch: $OUT"
  assert_denied "cd x && git push -f origin main"
  assert_denied "gh pr merge 5"
  assert_denied "gh -R o/r pr merge 5 --squash"
  assert_denied "git push origin +HEAD:refs/heads/master"
  assert_denied "git -C . push --force-with-lease origin dev"
  assert_denied "echo hi; git push origin HEAD:develop"
  assert_denied "git push"                                   # cwd is the main checkout, on main
  assert_denied "git push origin :main"
  STRAWHATS_PROTECTED="release/*" assert_denied "git push origin release/1"
}
test_ac16_hook_allows_everything_else() {
  new_repo
  assert_allowed "git push origin strawhats/x"
  assert_allowed "git push -u origin strawhats/demo"
  assert_allowed "git push origin HEAD" "$CREW"              # HEAD is strawhats/demo there
  assert_allowed "git push" "$CREW"
  assert_allowed "git status && git log --oneline"
  assert_allowed "gh pr create --title merge --body main"
  assert_allowed "gh pr view 5"
  assert_allowed "echo git push origin main"
  assert_allowed "git push origin v1.0"
  STRAWHATS_PROTECTED="release/*" assert_allowed "git push origin dev"   # main stays protected as the run base
}
test_ac16_hook_follows_cd_into_worktree() {
  new_repo
  assert_allowed "cd $CREW && git push origin HEAD"
  assert_denied "cd $CREW && git push origin HEAD:main"
}
test_ac16_hook_active_in_waiting_state_only_while_run_is_live() {
  new_repo
  "$SH" state waiting "question" >/dev/null; assert_denied "git push origin main"
  "$SH" state done-local >/dev/null;         assert_allowed "git push origin main"
}
test_ac16_hook_inactive_without_run() {
  local d; d="$(mktemp -d "$TMP/plain.XXXXXX")"; cd "$d" || exit 1
  git init -q -b main; git commit -q --allow-empty -m base
  assert_allowed "git push origin HEAD:main"
  assert_allowed "gh pr merge 5"
  assert_allowed "git push origin main" "$TMP"              # not even a git repo
  assert_allowed "gh pr merge 5" "$TMP/does-not-exist"
}
test_ac16_hook_tolerates_bad_input() {
  new_repo
  OUT="$("$GUARD" <<<'' 2>&1)"; RC=$?; assert_rc 0
  OUT="$("$GUARD" <<<'{"tool_name":"Bash","cwd":"/nope"}' 2>&1)"; RC=$?; assert_rc 0
}
test_ac16_hooks_json_registers_guard() {
  local j="$REPO/hooks/hooks.json"
  jq -e '.hooks.PreToolUse[] | select(.matcher=="Bash") | .hooks[] | select(.type=="command" and (.command|contains("guard-git.sh")))' "$j" >/dev/null \
    || fail "guard-git.sh not registered under PreToolUse/Bash"
  jq -e '.hooks.Stop[].hooks[] | select(.command|contains("stop-guard.sh"))' "$j" >/dev/null || fail "Stop hook lost"
  [[ -x "$GUARD" ]] || fail "guard-git.sh is not executable"
}

# ---------- review round 1: regression tests (all fail on the pre-fix code) ----------
test_fix1_task_numbers_with_leading_zeros() {
  new_repo
  run "$SH" task start franky "x" --eta 08m --steps 08; assert_rc 0
  file_has "$SD/TASKS.md" "eta=8m steps=8 job=x"
  run "$SH" task tick franky "AC-1: y" --eta 09m; assert_rc 0
  run "$SH" board; assert_rc 0; assert_has "1/8"; assert_has "m/9m"
  run "$SH" task start usopp "x" --eta 09 --steps 010; assert_rc 0
  file_has "$SD/TASKS.md" "eta=9m steps=10 job=x"
}
test_fix1_task_rejects_zero_and_bare_eta() {
  new_repo
  run "$SH" task start franky "x" --eta 0m; assert_rc_ne 0; assert_has "--eta"
  run "$SH" task start franky "x" --eta 00; assert_rc_ne 0; assert_has "--eta"
  run "$SH" task start franky "x" --eta; assert_rc_ne 0; assert_has "--eta"
  run "$SH" task start franky "x" --eta 5m --steps 000; assert_rc_ne 0; assert_has "--steps"
  "$SH" task start franky "x" --eta 5m >/dev/null
  run "$SH" task tick franky "AC-1: y" --eta; assert_rc_ne 0; assert_has "--eta"
  run "$SH" task tick franky "AC-1: y" --eta 0m; assert_rc_ne 0; assert_has "--eta"
}
test_fix2_scope_uses_net_diff_reverted_file_clears() {
  new_repo; write_plan
  local wt; wt="$("$SH" worktree franky)"
  commit_file "$wt" bin/ok.sh; commit_file "$wt" README.md
  run "$SH" scope franky; assert_rc 2; assert_has "OFF-SLICE: README.md"
  git -C "$wt" checkout -q "$(cat "$SD/BRANCH")" -- README.md; git -C "$wt" commit -q -m "fix: revert README"
  run "$SH" scope franky; assert_rc 0; assert_has "scope ok"
}
test_fix2_scope_counts_both_sides_of_a_rename() {
  new_repo; write_plan
  commit_file "$CREW" src/old.sh                  # off-slice file already on the crew branch
  local wt; wt="$("$SH" worktree franky)"
  mkdir -p "$wt/bin"; git -C "$wt" mv src/old.sh bin/new.sh; git -C "$wt" commit -q -m "refactor: move"
  run "$SH" scope franky; assert_rc 2; assert_has "OFF-SLICE: src/old.sh"; assert_lacks "OFF-SLICE: bin/new.sh"
}
test_fix3_scope_empty_range_says_nothing_ahead() {
  new_repo; write_plan
  local wt; wt="$("$SH" worktree franky)"
  commit_file "$wt" bin/ok.sh
  "$SH" merge franky >/dev/null || fail "merge failed"
  run "$SH" scope franky; assert_rc 0; assert_has "nothing ahead of the crew branch"; assert_lacks "scope ok"
  run "$SH" scope usopp; assert_rc_ne 0                       # no branch at all is still an error
}
test_fix4_hook_judges_the_repo_the_push_targets() {
  new_repo
  local o; o="$(mktemp -d "$TMP/other.XXXXXX")"; git -C "$o" init -q -b main; git -C "$o" commit -q --allow-empty -m base
  assert_allowed "cd $o && git push origin main"
  assert_allowed "git -C $o push origin main"
  assert_allowed "git push origin main" "$o"
  assert_denied "cd $R && git push origin main" "$o"          # starts elsewhere, pushes inside the run's repo
  assert_denied "git -C $R push origin main" "$o"
  assert_denied "cd $o && cd $R && git push origin main"
  assert_allowed "cd $o && gh pr merge 5"
  assert_denied "cd $R && gh pr merge 5" "$o"
}
test_fix5_hook_ignores_quoted_text_and_heredocs() {
  new_repo
  assert_allowed 'git commit -m "feat: guard; gh pr merge is denied"'
  assert_allowed "git commit -m 'docs: git push origin main && gh pr merge 5'"
  assert_allowed 'git commit -m "x; git push origin main"'
  assert_allowed 'gh issue comment 5 --body "please do not gh pr merge"'
  assert_allowed 'gh issue comment 5 --body "pr merge"'
  assert_allowed $'git commit -F - <<\'EOF\'\nfeat: x\ngh pr merge 5\ngit push origin main\nEOF'
  assert_allowed $'git commit -m "$(cat <<\'EOF\'\nfeat: don\'t; gh pr merge 5\nEOF\n)"'
  assert_denied 'git commit -m "msg" && git push origin main'
  assert_denied 'echo "a; b" ; git push origin "HEAD:main"'
  assert_denied $'git commit -F - <<\'EOF\'\nfeat: x\nEOF\ngit push origin main'
  assert_denied 'git push origin "main"'
}
test_fix6_hook_sees_through_wrappers() {
  new_repo
  local c
  for c in "if true; then git push origin main; fi" "true && { git push origin main; }" "(git push origin main)" \
           "env FOO=1 git push origin main" "command git push origin main" "sudo git push origin main" \
           "exec git push origin main" "nohup git push origin main" "for i in 1; do git push origin main; done" \
           "env -i git push origin main" "echo \$(git push origin main)" "if true; then gh pr merge 5; fi" \
           "env GH_TOKEN=x gh pr merge 5"; do
    assert_denied "$c"
  done
}
test_fix6_hook_denies_glob_refspecs_all_and_mirror() {
  new_repo
  assert_denied "git push origin 'refs/heads/*:refs/heads/*'"
  assert_denied "git push origin HEAD:refs/heads/rel*"
  assert_denied "git push --all origin"
  assert_denied "git push --mirror origin"
  assert_denied "git push origin --all"
  assert_allowed "git push --all origin" "$TMP"                # no run there
  assert_allowed "git push --tags origin" "$CREW"
}
test_z1_deny_message_does_not_teach_the_bypass() {
  new_repo
  hook "git push origin main"; assert_rc 2; assert_lacks "state aborted"; assert_lacks "stale run"
  hook "gh pr merge 5";        assert_rc 2; assert_lacks "state aborted"
}
test_z1_state_aborted_refused_in_headless_run() {
  new_repo
  STRAWHATS_HEADLESS=1 run "$SH" state aborted; assert_rc_ne 0; assert_has "only your buddy can abort a run"
  [[ "$(head -1 "$SD/STATE")" == running ]] || fail "state changed to $(head -1 "$SD/STATE")"
  STRAWHATS_HEADLESS=1 run "$SH" state waiting "q"; assert_rc 0                 # other states stay allowed
  run "$SH" state aborted; assert_rc 0                                          # the user's terminal can abort
}
# stale_run: backdate STATUS.md by N hours
stale_run() { touch -d "$1 hours ago" "$SD/STATUS.md"; }
test_z2_active_command_state_and_age() {
  new_repo; local st
  for st in running waiting; do "$SH" state "$st" >/dev/null; run "$SH" active; assert_rc 0; done
  stale_run 7; run "$SH" active; assert_rc 1
  STRAWHATS_STALE_HOURS=8 run "$SH" active; assert_rc 0
  STRAWHATS_STALE_HOURS=2 run "$SH" active; assert_rc 1
  touch "$SD/STATUS.md"; run "$SH" active; assert_rc 0                           # fresh again
  "$SH" state done-local >/dev/null; run "$SH" active; assert_rc 1
  cd "$TMP" && run "$SH" active; assert_rc 1                                     # not a git repo
}
test_z2_stale_run_stops_blocking_hook_go_and_start() {
  new_repo; stale_run 7
  assert_allowed "git push origin main"; assert_allowed "gh pr merge 5"
  : > "$CALLS"; run "$SH" go "another thing"; assert_rc 0; file_has "$CALLS" "claude -p /strawhats:go another thing"
  run "$SH" status; assert_has "stale"
  run "$SH" start demo2; assert_rc 0                                              # start is not blocked either
  assert_denied "git push origin main"                                            # the new run is fresh and guarded
}
test_z2_stale_run_stops_blocking_stop_guard() {
  new_repo; local tr="$TMP/transcript.jsonl" j
  transcript "$tr" "$START_OUT"
  j="$(jq -nc --arg c "$R" --arg t "$tr" '{cwd:$c,transcript_path:$t}')"
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 2; assert_has "don't stop yet"
  rm -f "$SD/.stop-blocks"; stale_run 7
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 0
}
test_b1_stop_guard_allows_stop_while_member_task_open() {
  new_repo; local tr="$TMP/transcript.jsonl" j
  transcript "$tr" "$START_OUT"
  j="$(jq -nc --arg c "$R" --arg t "$tr" '{cwd:$c,transcript_path:$t}')"
  "$SH" task start usopp "job" --eta 5m --steps 1 >/dev/null
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 0           # a member is mid-task (e.g. a subagent's Stop)
  "$SH" task done usopp >/dev/null
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 2; assert_has "don't stop yet"   # all done: guard blocks again
  rm -f "$SD/.stop-blocks"; "$SH" task start luffy "run" --eta 5m --steps 1 >/dev/null
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 2   # Luffy's own open task must not exempt Luffy
}
# stop_guard <transcript>: run the Stop hook for this repo; sets OUT, RC
stop_guard() { OUT="$(jq -nc --arg c "$R" --arg t "$1" '{cwd:$c,transcript_path:$t}' | "$REPO/hooks/stop-guard.sh" 2>&1)"; RC=$?; }
test_stop_guard_ignores_skill_text_status_and_board() {
  new_repo; local tr="$TMP/transcript.jsonl" st bd
  st="$("$SH" status)"; bd="$("$SH" board)"
  transcript "$tr" "$(cat "$REPO/user-skills/strawhats/SKILL.md")" "$(cat "$REPO/skills/go/SKILL.md")" "$st" "$bd"
  stop_guard "$tr"; assert_rc 0
}
test_stop_guard_blocks_on_this_runs_start_output() {
  new_repo; local tr="$TMP/transcript.jsonl"
  transcript "$tr" "$START_OUT"
  stop_guard "$tr"; assert_rc 2; assert_has "don't stop yet"
}
test_stop_guard_ignores_an_earlier_runs_start_output() {
  new_repo first; local tr="$TMP/transcript.jsonl" old="$START_OUT"
  "$SH" state aborted >/dev/null; "$SH" start second >/dev/null || fail "second start failed"
  transcript "$tr" "strawhats start first" "$old"
  stop_guard "$tr"; assert_rc 0
}
test_stop_guard_allows_stop_without_branch_or_base() {
  new_repo; local tr="$TMP/transcript.jsonl" f
  transcript "$tr" "strawhats start demo" "$START_OUT"
  for f in BRANCH BASE; do
    mv "$SD/$f" "$TMP/$f.bak"
    stop_guard "$tr"; assert_rc 0; [[ -z "$OUT" ]] || fail "$f missing: $OUT"
    : > "$SD/$f"; stop_guard "$tr"; assert_rc 0                                  # empty
    rm "$SD/$f"; mkdir "$SD/$f"; stop_guard "$tr"; assert_rc 0                   # unreadable (also as root)
    [[ -z "$OUT" ]] || fail "$f unreadable: $OUT"
    rmdir "$SD/$f"; mv "$TMP/$f.bak" "$SD/$f"
  done
}
# mtime <file>: epoch mtime, GNU then BSD
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
test_r3_stop_guard_allowed_stop_keeps_heartbeat() {
  new_repo; local tr="$TMP/transcript.jsonl" j m0
  transcript "$tr" "$START_OUT"
  j="$(jq -nc --arg c "$R" --arg t "$tr" '{cwd:$c,transcript_path:$t}')"
  touch -d "330 minutes ago" "$SD/STATUS.md"; m0="$(mtime "$SD/STATUS.md")"
  local i; for i in 1 2 3; do OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; done
  assert_rc 0                                                                    # third Stop is allowed
  [[ "$(mtime "$SD/STATUS.md")" == "$m0" ]] || fail "stop-guard refreshed STATUS.md mtime"
  STRAWHATS_STALE_HOURS=5 run "$SH" active; assert_rc 1                          # 5.5h old: stale at 5h, not kept alive
}
test_r3_mtime_has_bsd_fallback() {
  local bad; bad="$(grep -rn 'stat -c %Y' "$REPO/bin" "$REPO/hooks" | grep -v 'stat -f %m' || true)"
  [[ -z "$bad" ]] || fail "stat -c without the BSD fallback: $bad"
}
test_z4_install_chmods_guard_git() {
  grep -E '^chmod \+x .*hooks/guard-git\.sh' "$REPO/install.sh" >/dev/null || fail "install.sh does not chmod hooks/guard-git.sh"
}
# write_installed <file> <installPath...>: installed_plugins.json in the real multi-line shape; entries in the order given
# (all but the last are scope=project, the last is scope=user)
write_installed() {
  local f="$1" n=$# i=0 sep="" p; shift
  mkdir -p "$(dirname "$f")"
  { printf '{\n  "version": 2,\n  "plugins": {\n    "strawhats@strawhats": [\n'
    for p in "$@"; do
      i=$((i + 1)); local sc=project; (( i == n - 1 )) && sc=user
      printf '%s      {\n        "scope": "%s",\n        "installPath": "%s",\n        "version": "x"\n      }' "$sep" "$sc" "$p"; sep=$',\n'
    done
    printf '\n    ]\n  }\n}\n'; } > "$f"
}
test_z3_doctor_warns_when_plugin_cache_differs() {
  export CLAUDE_CONFIG_DIR="$TMP/cc-z3"; local c="$CLAUDE_CONFIG_DIR/plugins/cache/strawhats/strawhats/0.1.0"
  run "$SH" doctor; assert_rc 0; assert_has "home"; assert_has "ok   plugin cache: not located"   # no installed_plugins.json: says so, never warns
  assert_lacks "warn plugin cache"
  mkdir -p "$c"; cp -r "$REPO/hooks" "$c/hooks"; write_installed "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json" "$c"
  run "$SH" doctor; assert_has "ok   plugin cache hooks match"
  echo "# drift" >> "$c/hooks/guard-git.sh"
  run "$SH" doctor; assert_has "warn plugin cache"; assert_has "install.sh"
}
# ---------- bugfixes: doctor hang / false cache warning, stop-guard log archive ----------
test_bug1_doctor_empty_hooks_no_hang() {
  export CLAUDE_CONFIG_DIR="$TMP/cc-b1"; local c="$CLAUDE_CONFIG_DIR/plugins/cache/strawhats/strawhats/0.2.0"
  mkdir -p "$c/hooks"; write_installed "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json" "$c"
  # GNU xargs hides the bug (it gives the child /dev/null); BSD xargs without -r runs `cat` on the open stdin and blocks.
  # This shim has BSD semantics: empty input and no -r -> the command blocks; otherwise defer to the real xargs.
  mkdir -p "$TMP/bsdbin"; local real; real="$(command -v xargs)"
  printf '#!/bin/bash\nr=0; for a in "$@"; do [[ "$a" == -*r* ]] && r=1; done\nin="$(cat; echo x)"\nif [[ "$in" == x && $r == 0 ]]; then exec sleep 30; fi\nprintf "%%s" "${in%%x}" | exec %s "$@"\n' "$real" > "$TMP/bsdbin/xargs"
  chmod +x "$TMP/bsdbin/xargs"
  PATH="$TMP/bsdbin:$PATH" run timeout 2 "$SH" doctor
  [[ "$RC" != 124 ]] || fail "doctor hung (killed by timeout 2) with an empty cache hooks dir"
  assert_rc 0; assert_has "home"
}
test_bug2_doctor_uses_installed_version() {
  export CLAUDE_CONFIG_DIR="$TMP/cc-b2"; local base="$CLAUDE_CONFIG_DIR/plugins/cache/strawhats/strawhats" ip="$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
  mkdir -p "$base/0.2.0"; cp -r "$REPO/hooks" "$base/0.2.0/hooks"                  # installed, matches the clone
  sleep 1; mkdir -p "$base/0.1.0"; cp -r "$REPO/hooks" "$base/0.1.0/hooks"; echo "# stale" >> "$base/0.1.0/hooks/guard-git.sh"   # newer mtime, drifted, not installed
  write_installed "$ip" "$base/0.2.0"
  run "$SH" doctor; assert_rc 0; assert_lacks "warn plugin cache"; assert_has "ok   plugin cache hooks match"
  mkdir -p "$TMP/other-project"; write_installed "$ip" "$TMP/other-project/none" "$base/0.2.0"   # project entry first, user second (A1)
  run "$SH" doctor; assert_rc 0; assert_lacks "warn plugin cache"; assert_has "ok   plugin cache hooks match"
  rm -f "$ip"; run "$SH" doctor; assert_rc 0; assert_lacks "warn plugin cache"; assert_has "ok   plugin cache: not located"   # A5
  write_installed "$ip" "$REPO"; run "$SH" doctor; assert_rc 0; assert_lacks "warn plugin cache"   # runs from the clone: quiet
}
test_bug3_start_archives_stop_guard_log() {
  new_repo first
  echo "- stop-guard: allowed stop" > "$SD/.stop-guard.log"
  "$SH" state aborted >/dev/null; "$SH" start second >/dev/null || fail "second start failed"
  local arc; arc="$(ls -d "$SD"/runs/*-first)"
  [[ -f "$arc/.stop-guard.log" ]] || fail ".stop-guard.log not archived into $arc"
  [[ ! -e "$SD/.stop-guard.log" ]] || fail ".stop-guard.log left in the live run folder"
}
# ---------- followups: stale member tasks, unreadable plugin cache (AC-1, AC-2, Z1, Z2) ----------
test_ac1_stop_guard_stale_member_task_does_not_exempt() {
  new_repo; local tr="$TMP/transcript.jsonl" j
  transcript "$tr" "$START_OUT"
  j="$(jq -nc --arg c "$R" --arg t "$tr" '{cwd:$c,transcript_path:$t}')"
  export STRAWHATS_TASK_TTL_MIN=5
  "$SH" task start usopp "job" --eta 5m --steps 1 >/dev/null
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 0           # fresh open task: allowed
  rm -f "$SD/.stop-blocks"; backdate usopp 10
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 2; assert_has "don't stop yet"   # abandoned task (10m > 5m): guard blocks
  rm -f "$SD/.stop-blocks"; export STRAWHATS_TASK_TTL_MIN=30
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 0           # Z1: same age, longer TTL: still counts as working
  rm -f "$SD/.stop-blocks"; backdate usopp -60                                    # clock skew: epoch 60m in the future must not exempt
  OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 2
  "$SH" task done usopp >/dev/null; "$SH" task start usopp "job2" --eta 5m --steps 1 >/dev/null
  local v; for v in 0 "" abc; do                                                  # fresh task: TTL 0/empty/abc fall back to 30, so it exempts
    rm -f "$SD/.stop-blocks"; export STRAWHATS_TASK_TTL_MIN="$v"
    OUT="$("$REPO/hooks/stop-guard.sh" <<<"$j" 2>&1)"; RC=$?; assert_rc 0
  done
  unset STRAWHATS_TASK_TTL_MIN
}
# doctor_with <json>: doctor with a given installed_plugins.json; ONLY_PY=1 hides jq from PATH
doctor_with() {
  export CLAUDE_CONFIG_DIR="$TMP/cc-ac2"; mkdir -p "$CLAUDE_CONFIG_DIR/plugins"
  printf '%s' "$1" > "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
  if [[ "${ONLY_PY:-}" == 1 ]]; then
    local nb="$TMP/nojq"; rm -rf "$nb"; mkdir -p "$nb"; local c
    for c in bash sh env git python3 awk sed grep cat tr head tail sort find xargs cksum cp rm mkdir dirname basename stat date touch mktemp cut wc ls sleep claude gh timeout; do
      [[ -e "$nb/$c" ]] || { local pth; pth="$(command -v "$c" 2>/dev/null)" && [[ "$pth" == /* ]] && ln -s "$pth" "$nb/$c"; }
    done
    PATH="$nb" run "$SH" doctor
    PATH="$nb" command -v jq >/dev/null && fail "fixture: jq still visible"
  else run "$SH" doctor; fi
}
test_ac2_doctor_unreadable_plugins_json_jq_path() {
  local bad
  for bad in '{ not json' '[]' '{}' '{"plugins":[]}'; do
    doctor_with "$bad"; assert_rc 0; assert_has "warn plugin cache: installed_plugins.json unreadable"; assert_lacks "ok   plugin cache"
  done
}
test_ac2_doctor_unreadable_plugins_json_python_path() {
  local bad; export ONLY_PY=1
  for bad in '{ not json' '[]' '{}' '{"plugins":[]}'; do
    doctor_with "$bad"; assert_rc 0; assert_has "warn plugin cache: installed_plugins.json unreadable"; assert_lacks "ok   plugin cache"
  done
}
test_ac2_doctor_valid_json_without_strawhats_is_not_unreadable() {
  local ok='{"version":2,"plugins":{"other@x":[]}}'
  doctor_with "$ok"; assert_rc 0; assert_lacks "unreadable"
  ONLY_PY=1 doctor_with "$ok"; assert_rc 0; assert_lacks "unreadable"
}
test_fix8_unknown_first_word_always_dies() {
  new_repo "demo"; "$SH" state aborted >/dev/null
  local a
  for a in "tsk" "merg franky" "taks tick franky x" "add dark mode"; do
    : > "$CALLS"
    # shellcheck disable=SC2086
    run "$SH" $a; assert_rc_ne 0; assert_has "unknown command: ${a%% *}"
    [[ ! -s "$CALLS" ]] || fail "claude was called for '$a': $(cat "$CALLS")"
  done
  : > "$CALLS"; run "$SH" taks tick franky "AC-3: x"; assert_rc_ne 0; assert_has "unknown command: taks"
  [[ ! -s "$CALLS" ]] || fail "claude was called: $(cat "$CALLS")"
  run "$SH" go add dark mode; assert_rc 0                                   # unquoted needs 'go'
  file_has "$CALLS" "claude -p /strawhats:go add dark mode"
  STRAWHATS_HEADLESS=1 run "$SH" go add dark mode; assert_rc_ne 0; assert_has "nested run refused"
}
test_fix8_go_refuses_while_run_active() {
  new_repo; local st
  for st in running waiting; do
    "$SH" state "$st" >/dev/null; : > "$CALLS"
    run "$SH" go "another thing"; assert_rc_ne 0; assert_has "a run is already active"
    run "$SH" "another thing"; assert_rc_ne 0; assert_has "a run is already active"
    [[ ! -s "$CALLS" ]] || fail "claude was called in state $st: $(cat "$CALLS")"
  done
  "$SH" state aborted >/dev/null
  run "$SH" go "another thing"; assert_rc 0
}

# ---------- lessons: local, private, never pushed ----------
# les_setup: private HOME, a temp crew clone (STRAWHATS_HOME) with a bare origin, and a gh stub that succeeds.
# Sets W (work dir), CLONE, ORIGIN, L (lessons folder).
les_setup() {
  W="$(mktemp -d "$TMP/les.XXXXXX")"; CLONE="$W/crew"; ORIGIN="$W/origin.git"
  export HOME="$W/home" CLAUDE_CONFIG_DIR="$W/claude" XDG_CONFIG_HOME="$W/config"
  L="$HOME/.local/share/strawhats/lessons"
  mkdir -p "$HOME" "$CLONE" "$W/bin"
  cp -R "$REPO"/* "$REPO/.claude-plugin" "$CLONE"/     # the glob skips .git: never the real repository
  git init -q --bare "$ORIGIN"
  git -C "$CLONE" init -q -b main; git -C "$CLONE" add -A; git -C "$CLONE" commit -q -m "chore: crew"
  git -C "$CLONE" remote add origin "$ORIGIN"; git -C "$CLONE" push -q origin main
  export STRAWHATS_HOME="$CLONE"
  printf '#!/bin/sh\nprintf "gh %%s\\n" "$*" >> "$CALLS"\nexit 0\n' > "$W/bin/gh"; chmod +x "$W/bin/gh"
  export PATH="$W/bin:$PATH"; : > "$CALLS"
  cd "$W" || exit 1
}
# learn <name> <text>: run learn with the text on stdin; sets OUT and RC
learn() { run "$SH" learn "$1" <<< "$2"; }
learn_ok() { learn "$1" "$2"; assert_rc 0; }
crew_snapshot() {
  git -C "$CLONE" status --porcelain --ignored; git -C "$CLONE" rev-parse HEAD
  git -C "$CLONE" branch --list --all; git -C "$CLONE" worktree list
}
tree_sum() { (cd "$1" && find . -type f | sort | xargs -r cksum); }

test_les_no_push_no_pr() {
  les_setup; new_repo
  local refs; refs="$(git -C "$ORIGIN" for-each-ref)"
  learn_ok zoro "look twice"; learn_ok proposals "change the playbook"
  [[ "$(git -C "$ORIGIN" for-each-ref)" == "$refs" ]] || fail "origin refs changed"
  [[ ! -s "$CALLS" ]] || fail "gh/claude was called: $(cat "$CALLS")"
}
test_les_old_commands_gone() {
  les_setup; new_repo
  local c; for c in learn-start learn-finish; do run "$SH" "$c"; assert_rc 1; assert_has "unknown command: $c"; done
  run "$SH" --help; assert_rc 0; assert_has "strawhats learn <member"; assert_has "strawhats lessons"
  assert_has "STRAWHATS_LESSONS_DIR"; assert_lacks "learn-start"
}
test_les_crew_repo_untouched() {
  les_setup; new_repo
  local before; before="$(crew_snapshot)"
  learn_ok franky "keep it small"; learn_ok proposals "a new step"
  [[ "$(crew_snapshot)" == "$before" ]] || fail "crew repo changed: $(crew_snapshot)"
}
test_les_paths_and_output() {
  les_setup
  run "$SH" lessons; assert_rc 0; [[ "$OUT" == "$L" ]] || fail "path: $OUT"
  [[ ! -e "$HOME/.local" ]] || fail "'lessons' created something"
  run "$SH" lessons usopp; assert_rc 0
  [[ "$OUT" == "$(cat "$CLONE/memory/usopp.md")" ]] || fail "starter only expected: $OUT"
  [[ ! -e "$HOME/.local" ]] || fail "'lessons usopp' created something"
  learn_ok Usopp "x"; [[ "$OUT" == "$L/usopp.md" ]] || fail "learn prints only the path: $OUT"
  learn_ok proposals "y"; [[ "$OUT" == "$L/PROPOSALS.md" ]] || fail "proposals path: $OUT"
  export STRAWHATS_LESSONS_DIR="$W/elsewhere"
  learn_ok usopp "z"; [[ "$OUT" == "$W/elsewhere/usopp.md" ]] || fail "override ignored: $OUT"
}
test_les_cross_project() {
  les_setup; new_repo alpha
  learn_ok nami "written in alpha"
  new_repo beta
  run "$SH" lessons nami; assert_rc 0
  local expect; expect="$(cat "$CLONE/memory/nami.md"; printf '\n# Local lessons (unreviewed): %s\n' "$L/nami.md"; cat "$L/nami.md")"
  [[ "$OUT" == "$expect" ]] || fail "order/header: $OUT"
}
test_les_no_final_newlines() {
  les_setup
  printf 'starter without newline' > "$CLONE/memory/robin.md"
  mkdir -p "$L"; printf -- '- hand edited' > "$L/robin.md"
  learn_ok robin "next one"
  grep -qx -- '- hand edited' "$L/robin.md" || fail "entries glued: $(cat "$L/robin.md")"
  grep -qxE -- '- [0-9]{4}-[0-9]{2}-[0-9]{2}: next one' "$L/robin.md" || fail "new entry: $(cat "$L/robin.md")"
  run "$SH" lessons robin; assert_rc 0
  assert_has "$(printf 'starter without newline\n\n# Local lessons (unreviewed): ')"
}
test_les_install_keeps_lessons() {
  les_setup
  learn_ok brook "survive the reinstall"; learn_ok proposals "me too"
  local before; before="$(tree_sum "$L")"
  local i; for i in 1 2; do STRAWHATS_BIN_DIR="$W/bin" run "$CLONE/install.sh"; assert_rc 0; done
  [[ "$(tree_sum "$L")" == "$before" ]] || fail "lessons changed by install.sh"
}
test_les_proposals_only_stored() {
  les_setup
  local before; before="$(tree_sum "$CLONE/souls"; tree_sum "$CLONE/playbooks")"
  learn_ok proposals "$(printf 'target: souls/zoro.md\nchange: PROPOSAL-MARKER')"
  run "$SH" lessons proposals; assert_rc 0; assert_has "PROPOSAL-MARKER"
  assert_has "# Local lessons (unreviewed): $L/PROPOSALS.md"
  grep -qx 'target: souls/zoro.md' "$L/PROPOSALS.md" || fail "text not stored as given"
  grep -qx -- '- Status: proposed' "$L/PROPOSALS.md" || fail "no status line"
  local m; for m in luffy nami zoro franky usopp robin brook chopper rayleigh; do
    run "$SH" lessons "$m"; assert_rc 0; assert_lacks "PROPOSAL-MARKER"
  done
  [[ "$(tree_sum "$CLONE/souls"; tree_sum "$CLONE/playbooks")" == "$before" ]] || fail "souls/playbooks changed"
}
# refused <dir>: learn must fail, name the override variable and create nothing
les_refused() {
  STRAWHATS_LESSONS_DIR="$1" learn zoro "nope"; assert_rc 1; assert_has "STRAWHATS_LESSONS_DIR"
  STRAWHATS_LESSONS_DIR="$1" learn proposals "nope"; assert_rc 1
}
test_les_refuses_git_repo() {
  les_setup; new_repo
  les_refused "$R/notes/lessons"; [[ ! -e "$R/notes" ]] || fail "created a folder in the repo"
  les_refused "$R"; [[ ! -e "$R/zoro.md" ]] || fail "wrote into the repo"
  les_refused "$CLONE/memory"; [[ -z "$(git -C "$CLONE" status --porcelain)" ]] || fail "wrote into the crew repo"
  les_refused "$R/.git/lessons"; [[ ! -e "$R/.git/lessons" ]] || fail "created a folder in .git"
  ln -s "$R" "$W/link"; les_refused "$W/link/sub"; [[ ! -e "$R/sub" ]] || fail "followed a symlink into the repo"
  les_refused "$W/missing/../${R##*/}/sneaky"; [[ ! -e "$R/sneaky" && ! -e "$W/missing" ]] || fail "'..' got through"
  # git environment variables must not hide the repo
  GIT_CEILING_DIRECTORIES="$R" les_refused "$R/bin/deep"; [[ ! -e "$R/bin/deep" ]] || fail "ceiling hid the repo"
  GIT_DIR="$W/nowhere" les_refused "$R/x"; [[ ! -e "$R/x" ]] || fail "GIT_DIR hid the repo"
  GIT_COMMON_DIR="$W/nowhere" les_refused "$R/y"; [[ ! -e "$R/y" ]] || fail "GIT_COMMON_DIR hid the repo"
  # a home folder that is itself a repo (dotfiles)
  git init -q "$HOME"; learn zoro "nope"; assert_rc 1; assert_has "STRAWHATS_LESSONS_DIR"
  [[ ! -e "$HOME/.local" ]] || fail "created a folder under a repo home"
}
test_les_refuses_relative() {
  les_setup
  les_refused "rel/lessons"; [[ ! -e "$W/rel" ]] || fail "created a relative folder"
}
test_les_refuses_bad_target() {
  les_setup; mkdir -p "$L"; echo secret > "$W/outside"
  ln -s "$W/outside" "$L/zoro.md"
  learn zoro "nope"; assert_rc 1; assert_has "symlink"
  [[ "$(cat "$W/outside")" == secret ]] || fail "wrote through the symlink"
  ln -s "$W/not-yet" "$L/nami.md"; learn nami "nope"; assert_rc 1; [[ ! -e "$W/not-yet" ]] || fail "dangling symlink followed"
  mkdir "$L/robin.md"; learn robin "nope"; assert_rc 1; assert_has "not a regular file"
}
test_les_reads_never_plant_or_refuse() {
  les_setup; new_repo
  mkdir -p "$R/rel"; echo PLANTED > "$R/rel/zoro.md"
  STRAWHATS_LESSONS_DIR=rel run "$SH" lessons zoro; assert_rc 0; assert_lacks "PLANTED"; assert_has "relative"
  STRAWHATS_LESSONS_DIR="$R/rel" run "$SH" lessons zoro; assert_rc 0; assert_has "PLANTED"; assert_has "inside a git repository"
}
test_les_private_modes() {
  les_setup
  umask 022
  learn_ok zoro "a"; learn_ok proposals "b"
  [[ "$(stat -c %a "$L")" == 700 ]] || fail "new folder mode $(stat -c %a "$L")"
  [[ "$(stat -c %a "$L/zoro.md")" == 600 && "$(stat -c %a "$L/PROPOSALS.md")" == 600 ]] || fail "new file modes"
  chmod 755 "$L"; chmod 644 "$L/zoro.md" "$L/PROPOSALS.md"
  learn_ok zoro "c"; learn_ok proposals "d"
  [[ "$(stat -c %a "$L")" == 700 ]] || fail "loose folder kept"
  [[ "$(stat -c %a "$L/zoro.md")" == 600 && "$(stat -c %a "$L/PROPOSALS.md")" == 600 ]] || fail "loose files kept"
}
test_les_input() {
  les_setup
  local t
  for t in "" "   " "$(printf ' \t\r\n\r\n ')"; do learn zoro "$t"; assert_rc 1; assert_has "empty"; learn proposals "$t"; assert_rc 1; done
  run "$SH" learn zoro </dev/null; assert_rc 1
  for t in sanji ../zoro2 PROPOSALS.md ""; do learn "$t" "x"; assert_rc 1; assert_has "unknown member"; done
  run "$SH" lessons sanji; assert_rc 1; assert_has "unknown member"
  run "$SH" learn <<< x; assert_rc 1; assert_has "usage"
  run "$SH" learn zoro "as an argument" <<< x; assert_rc 1; assert_has "usage"
  run "$SH" lessons zoro nami; assert_rc 1; assert_has "usage"
  [[ ! -e "$L" ]] || fail "rejected input wrote something"
  local lit='run `touch pwned1` and $(touch pwned2) %s \n "q"'
  run "$SH" learn zoro <<'STRAWHATS_LESSON'
  run `touch pwned1` and $(touch pwned2) %s \n "q"
STRAWHATS_LESSON
  assert_rc 0; file_has "$L/zoro.md" ": $lit"
  [[ ! -e "$W/pwned1" && ! -e "$W/pwned2" ]] || fail "text was executed"
  learn_ok franky "$(printf 'first line\r\nsecond line\nEOF\n')"
  [[ "$(wc -l < "$L/franky.md")" == 1 ]] || fail "lesson not folded: $(cat "$L/franky.md")"
  grep -qxE -- '- [0-9-]{10}: first line second line EOF' "$L/franky.md" || fail "folded: $(cat "$L/franky.md")"
}
test_les_no_project_names() {
  les_setup; new_repo zebraslug
  local proj="$W/quokkaproject"; mv "$R" "$proj"; cd "$proj" || exit 1
  git worktree repair .strawhats/wt/crew >/dev/null 2>&1
  local status; status="$(cat .strawhats/STATUS.md)"
  learn_ok zoro "generic advice"; learn_ok proposals "generic change"
  ! grep -rqE 'zebraslug|quokkaproject' "$L" || fail "project or slug stored: $(cat "$L"/*)"
  grep -qxE -- '- [0-9]{4}-[0-9]{2}-[0-9]{2}: generic advice' "$L/zoro.md" || fail "lesson format: $(cat "$L/zoro.md")"
  grep -qxE '## [0-9]{4}-[0-9]{2}-[0-9]{2}' "$L/PROPOSALS.md" || fail "proposal heading: $(cat "$L/PROPOSALS.md")"
  [[ "$(cat .strawhats/STATUS.md)" == "$status" ]] || fail "learn wrote to the project"
}
test_les_no_run_needed() {
  les_setup
  git rev-parse --git-dir >/dev/null 2>&1 && fail "fixture: $W is inside a git repo"
  learn_ok chopper "no repo, no run"
  [[ ! -e "$W/.strawhats" ]] || fail "created a run folder"
}

# ---------- affected ----------
# aff_repo [file...]: temp repo holding the map read from stdin plus the files, committed on main; then on branch feat
aff_repo() {
  R="$(mktemp -d "$TMP/aff.XXXXXX")"; cd "$R" || exit 1
  git init -q -b main; cat > strawhats.modules
  local f; for f in "$@"; do aff_put "$f"; done
  git add -A; git commit -q -m base; git switch -q -c feat
}
aff_put() { mkdir -p "$(dirname "./$1")"; echo "${2:-x}" >> "./$1"; }
aff_commit() { git add -A; git commit -q -m change; }
# aff <rc> [args...]: run affected; stdout must equal the text on stdin exactly; stderr is left in ERR
aff() {
  local rc="$1" want; shift; want="$(cat)"
  OUT="$("$SH" affected "$@" 2>"$TMP/aff.err")"; RC=$?; ERR="$(cat "$TMP/aff.err")"
  assert_rc "$rc"
  [[ "$OUT" == "$want" ]] || fail "stdout differs (stderr: $ERR)"$'\n'"$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$OUT"))"
}
# aff_err <text> [args...]: exit 1, nothing on stdout, the text on stderr
aff_err() {
  local msg="$1"; shift
  aff 1 "$@" </dev/null
  [[ "$ERR" == *"$msg"* ]] || fail "stderr lacks '$msg': $ERR"
}
# aff_shop: web uses api uses db; assets has no tests; a and b use each other
aff_shop() {
  aff_repo db/x api/x web/x assets/x a/x b/x <<'EOF'
# invented shop
[web]
paths: web/
tests: make web
tests: make lint
uses: api
[api]
paths: api/
tests: make api
tests: make lint
uses: db
[db]
paths: db/
tests: make db
[assets]
paths: assets/
tests: none
[a]
paths: a/
tests: make a
uses: b
[b]
paths: b/
tests: make b
uses: a
[meta]
paths: strawhats.modules
tests: make meta
EOF
}

test_aff_uses_indirect() {
  aff_shop; aff_put db/x; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
module: web (uses api)
module: api (uses db)
module: db (changed)
test: make web
test: make lint
test: make api
test: make db
EOF
}
test_aff_uses_not_backwards() {
  aff_shop; aff_put web/x; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
module: web (changed)
test: make web
test: make lint
EOF
}
test_aff_uses_cycle() {
  aff_shop; aff_put b/x; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
module: a (uses b)
module: b (changed)
test: make a
test: make b
EOF
}
test_aff_uses_first_due_before_round() {
  # mid comes first and top lists it first: mid joins in the same round, so top must still name low
  aff_repo low/x mid/x top/x <<'EOF'
[mid]
paths: mid/
tests: t mid
uses: low
[top]
paths: top/
tests: t top
uses: mid low
[low]
paths: low/
tests: t low
EOF
  aff_put low/x
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
note: no commits ahead of main; only uncommitted and untracked files count
module: mid (uses low)
module: top (uses low)
module: low (changed)
test: t mid
test: t top
test: t low
EOF
}

aff_one() {   # one module "lib" over lib/, one "other" so that a wrong claim would show
  aff_repo lib/a lib/b other/x <<'EOF'
[lib]
paths: lib/
tests: t lib
[other]
paths: other/
paths: strawhats.modules
tests: t other
EOF
}
aff_lib_due() {   # <changed count>
  aff 0 <<EOF
result: affected
base: main
changed: $1 files
module: lib (changed)
test: t lib
EOF
}
test_aff_changes_committed() { aff_one; aff_put lib/a; aff_commit; aff_lib_due 1; }
test_aff_changes_staged() { aff_one; aff_put lib/a; git add -A; git status --porcelain | grep -q '^M ' || fail fixture
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (changed)
test: t lib
EOF
}
test_aff_changes_unstaged() { aff_one; aff_put other/x; aff_commit; aff_put lib/a
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
module: lib (changed)
module: other (changed)
test: t lib
test: t other
EOF
}
test_aff_changes_untracked() { aff_one; aff_put other/x; aff_commit; git reset -q --hard main; aff_put lib/new
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (changed)
test: t lib
EOF
}
test_aff_changes_staged_then_undone() {
  aff_one; aff_put lib/a y; git add -A; git show main:lib/a > lib/a; aff_put other/x
  git commit -q -m other -- other/x
  [[ -z "$(git diff --name-only main -- lib)" ]] || fail fixture
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
module: lib (changed)
module: other (changed)
test: t lib
test: t other
EOF
}
test_aff_changes_committed_then_undone_in_tree() {
  aff_one; aff_put lib/a; aff_commit; git show main:lib/a > lib/a; aff_lib_due 1
}
test_aff_changes_deleted() { aff_one; git rm -q lib/a; aff_commit; aff_lib_due 1; rm lib/b; aff_lib_due 2; }
test_aff_changes_rename_both_sides() {
  aff_one; git mv lib/a other/a; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
module: lib (changed)
module: other (changed)
test: t lib
test: t other
EOF
}
test_aff_changes_diff_config_ignored() {
  aff_one; git config diff.relative true; git config diff.renames true; aff_put lib/a; aff_commit
  cd lib || exit 1; aff_lib_due 1
}

# aff_all <base> <why> [extra line...]: a two module map where everything is due
aff_all() {
  local base="$1" why="$2"; shift 2
  aff 0 <<EOF
result: all
base: $base
changed: ${CHANGED:-unknown}
why: $why
${1:+$1
}module: lib (all)
module: other (all)
test: t lib
test: t other
EOF
}
test_aff_all_unmapped() {
  aff_one; aff_put stray.txt; aff_put lib/a; aff_commit
  CHANGED="2 files" aff_all main "unmapped file: stray.txt"
}
test_aff_all_unmapped_more_and_odd_names() {
  aff_one; local i; for i in 01 02 03 04 05 06 07 08 09 10 11 12; do aff_put "u$i"; done
  local want="result: all
base: main
changed: 12 files"
  for i in 01 02 03 04 05 06 07 08 09 10; do want+=$'\n'"why: unmapped file: u$i"; done
  want+="
why: and 2 more unmapped files
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (all)
module: other (all)
test: t lib
test: t other"
  aff 0 <<< "$want"
  rm u*; printf 'x' > $'n\nl'
  aff 0 <<'EOF'
result: all
base: main
changed: 1 files
why: unmapped file: n?l
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (all)
module: other (all)
test: t lib
test: t other
EOF
  rm $'n\nl'; printf x > 'lib/$(touch pwned)'; printf x > 'lib/a]b'; printf x > 'lib/@'; printf x > $'lib/\xff'
  aff 0 <<'EOF'
result: affected
base: main
changed: 4 files
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (changed)
test: t lib
EOF
  [[ ! -e pwned ]] || fail "a file name was executed"
}
test_aff_all_map_changed() {
  aff_one; echo '# edit' >> strawhats.modules; aff_put stray; aff_commit
  CHANGED="2 files" aff_all main "the map itself changed or is not committed"
}
test_aff_all_map_untracked() {
  aff_one; git rm -q --cached strawhats.modules; git commit -q -m untrack; git branch -q -f main HEAD
  CHANGED="1 files" aff_all main "the map itself changed or is not committed" "note: no commits ahead of main; only uncommitted and untracked files count"
  echo strawhats.modules >> .git/info/exclude
  CHANGED="0 files" aff_all main "the map itself changed or is not committed" "warn: [other] path matches nothing: strawhats.modules (a folder needs a trailing /)
note: no commits ahead of main; only uncommitted and untracked files count"
}
test_aff_all_no_base_main() {
  aff_one; git switch -q main; aff_all none "no base branch found (pass --base <ref>)"
  aff_put lib/a
  aff 0 --base HEAD <<'EOF'
result: affected
base: HEAD
changed: 1 files
note: no commits ahead of HEAD; only uncommitted and untracked files count
module: lib (changed)
test: t lib
EOF
}
test_aff_all_no_base_master_with_leftover_main() {
  aff_one; git switch -q -c master; git branch -q -f main HEAD; git switch -q main; aff_put lib/a; aff_commit; git switch -q master
  aff_all none "no base branch found (pass --base <ref>)"
}
test_aff_all_no_base_both() {
  aff_one; git branch -q master main; aff_put lib/a; aff_commit
  aff_all none "no base branch found (pass --base <ref>)"
}
test_aff_all_no_commits() {
  R="$(mktemp -d "$TMP/aff.XXXXXX")"; cd "$R" || exit 1; git init -q -b main
  printf '[lib]\npaths: lib/\ntests: t lib\n[other]\npaths: other/\ntests: t other\n' > strawhats.modules
  aff_all none "no commits yet"
}
test_aff_all_no_common_ancestor() {
  aff_one; git switch -q --orphan lone; git checkout -q main -- .; git commit -q -m lone
  aff_all main "no common ancestor with main"
}

# aff_bad <map text> <why line...>: a broken map prints only the why lines and the note
aff_bad() {
  printf '%b' "$1" > strawhats.modules; shift
  local want="result: all" w; for w in "$@"; do want+=$'\n'"why: $w"; done
  want+=$'\n'"note: no usable module list; run the project's full test suite"
  aff 3 <<< "$want"
}
test_aff_broken_missing() {
  aff_one; rm strawhats.modules
  local want="result: all
why: no strawhats.modules at the repository root
note: no usable module list; run the project's full test suite"
  aff 3 <<< "$want"
  mkdir strawhats.modules; aff 3 <<< "$want"
  rmdir strawhats.modules; printf '[a]\npaths: a\ntests: t\n' > strawhats.modules; chmod 000 strawhats.modules
  [[ -r strawhats.modules ]] || aff 3 <<< "$want"   # root can read anything
}
test_aff_broken_kinds() {
  aff_one
  local ok='[a]\npaths: lib/\ntests: t\n' B="broken map:"
  aff_bad "${ok}what is this\n" "$B line 4: malformed line"
  aff_bad "${ok}[bad name]\nbogus: 1\n" "$B line 4: malformed line"
  aff_bad "${ok}color: red\n" "$B line 4: unknown key: color"
  aff_bad "paths: x\n${ok}" "$B line 1: key before the first module"
  aff_bad "${ok}paths:\n" "$B line 4: empty value for paths"
  aff_bad "${ok}uses:  \n" "$B line 4: empty value for uses"
  aff_bad "[a]\npaths: x\ntests:\n" "$B line 3: empty value for tests"
  aff_bad "${ok}[a]\npaths: y\n" "$B line 4: duplicate module: a"
  aff_bad "[a]\ntests: t\n" "$B line 1: module a has no paths"
  aff_bad "[a]\npaths: x\n" "$B line 1: module a has no tests"
  aff_bad "${ok}tests: none\n" "$B line 4: tests: none beside another tests line"
  aff_bad "[a]\npaths: x\ntests: none\ntests: t\ntests: u\n" "$B line 4: tests: none beside another tests line"
  aff_bad "${ok}uses: a ghost\n" "$B line 4: unknown module in uses: ghost"
  aff_bad "${ok}uses: @ *\n" "$B line 4: unknown module in uses: @" "$B line 4: unknown module in uses: *"   # not "all keys"
  aff_bad "" "$B no modules"
  aff_bad "# only a comment\n\n" "$B no modules"
  aff_bad "${ok}  # indented comment\npaths: z # not a comment\n#\nuses : a\n" "$B line 7: unknown key: uses "
}
test_aff_broken_two_problems_in_line_order() {
  aff_one
  aff_bad '[a]\nuses: ghost\nnonsense\n' "broken map: line 1: module a has no paths" "broken map: line 1: module a has no tests" \
    "broken map: line 2: unknown module in uses: ghost" "broken map: line 3: malformed line"
}

test_aff_paths_star_stops_at_slash() {
  aff_repo README.md <<'EOF'
[docs]
paths: *.md
tests: t docs
[meta]
paths: strawhats.modules
tests: t meta
EOF
  aff_put src/prompts/system.md
  aff 0 <<'EOF'
result: all
base: main
changed: 1 files
why: unmapped file: src/prompts/system.md
note: no commits ahead of main; only uncommitted and untracked files count
module: docs (all)
module: meta (all)
test: t docs
test: t meta
EOF
}
test_aff_paths_kinds() {
  local files=(pkg-one/deep/er/f "my docs/a b.md" 'app/[id]/page' 'app/(group)/page' 'q?/f' 'a+b.{c}^$|/f' cfg/top shared/s)
  printf '%s\n' '[dirs]' 'paths: pkg*/' 'tests: t dirs' '[space]' 'paths:   my docs/a b.md  ' 'tests: sh -c "a: b" # kept' \
    '[lit]' 'paths: app/[id]/page' 'paths: app/(group)/page' 'paths: q?/f' 'paths: a+b.{c}^$|/f' 'tests: t lit' \
    '[cfg]' 'paths: cfg/*' 'paths: shared/' 'tests: t cfg' '[share]' 'paths: shared/s' 'paths: strawhats.modules' 'tests: none' \
    > "$TMP/aff.map"
  aff_repo "${files[@]}" < "$TMP/aff.map"
  local f; for f in "${files[@]}"; do aff_put "$f"; done
  aff 0 <<'EOF'
result: affected
base: main
changed: 8 files
note: no commits ahead of main; only uncommitted and untracked files count
module: dirs (changed)
module: space (changed)
module: lit (changed)
module: cfg (changed)
module: share (changed)
no-tests: share
test: t dirs
test: sh -c "a: b" # kept
test: t lit
test: t cfg
EOF
  git checkout -q .; aff_put cfg/sub/deeper     # cfg/* is only the files directly in cfg
  aff 0 <<'EOF'
result: all
base: main
changed: 1 files
why: unmapped file: cfg/sub/deeper
note: no commits ahead of main; only uncommitted and untracked files count
module: dirs (all)
module: space (all)
module: lit (all)
module: cfg (all)
module: share (all)
no-tests: share
test: t dirs
test: sh -c "a: b" # kept
test: t lit
test: t cfg
EOF
}
test_aff_paths_crlf_and_no_last_newline() {
  printf '[lib]\r\n paths: lib/ \r\ntests: t lib\r\n\r\n[m]\r\npaths: strawhats.modules\r\ntests: t m' > "$TMP/aff.map"
  aff_repo lib/a < "$TMP/aff.map"; aff_put lib/a; aff_commit; aff_lib_due 1
}
test_aff_paths_dead() {
  aff_repo lib/a old/f app/x <<'EOF'
[lib]
paths: lib/
tests: t lib
[old]
paths: old
tests: none
[app]
paths: app/
tests: t app
uses: old
[m]
paths: strawhats.modules
paths: old/f
tests: t m
EOF
  aff 0 <<'EOF'
result: affected
base: main
changed: 0 files
warn: [old] path matches nothing: old (a folder needs a trailing /)
note: no commits ahead of main; only uncommitted and untracked files count
module: old (dead path)
module: app (uses old)
no-tests: old
test: t app
EOF
}
test_aff_paths_dead_loses_to_changed_and_deleted_is_not_dead() {
  aff_repo lib/a gone <<'EOF'
[lib]
paths: lib/
paths: typo/
tests: t lib
[g]
paths: gone
tests: t g
EOF
  git rm -q gone; aff_commit; aff_put lib/a
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
warn: [lib] path matches nothing: typo/ (a folder needs a trailing /)
module: lib (changed)
module: g (changed)
test: t lib
test: t g
EOF
}

test_aff_base_run_base() {
  aff_one; git branch -q trunk; git branch -q crew trunk; git switch -q crew; aff_put lib/a; aff_commit
  mkdir .strawhats; echo trunk > .strawhats/BASE; echo crew > .strawhats/BRANCH; echo '/.strawhats/' >> .git/info/exclude
  git branch -q -D main
  local want="result: affected
base: trunk
changed: 1 files
module: lib (changed)
test: t lib"
  aff 0 <<< "$want"
  git switch -q -c crew--dev; aff 0 <<< "$want"
  git switch -q -c unrelated; aff_all none "no base branch found (pass --base <ref>)"
}
test_aff_base_origin() {
  aff_one; aff_put lib/a; aff_commit; git update-ref refs/remotes/origin/main main
  git remote add origin https://example.invalid/w.git; git branch -q master main; aff_put other/x; aff_commit
  local want="result: affected
base: origin/main
changed: 2 files
module: lib (changed)
module: other (changed)
test: t lib
test: t other"
  aff 0 <<< "$want"
  git switch -q main; git merge -q feat; aff 0 <<< "$want"        # on main: origin/main
  git switch -q feat; git update-ref refs/remotes/origin/master main
  aff_all none "no base branch found (pass --base <ref>)"          # both on origin: never fall back to local
  git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main; aff 0 <<< "$want"
  git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/nope
  aff_all none "no base branch found (pass --base <ref>)"
}
test_aff_base_master_flag_detached_ambiguous() {
  aff_one; git branch -q -m main master; aff_put lib/a; aff_commit
  git tag master HEAD                                              # a tag of the same name must not win
  local want="result: affected
base: master
changed: 1 files
module: lib (changed)
test: t lib"
  aff 0 <<< "$want"
  git checkout -q --detach; aff 0 <<< "$want"
  git tag -d master >/dev/null
  aff 0 --base HEAD <<'EOF'
result: none
base: HEAD
changed: 0 files
note: no commits ahead of HEAD; only uncommitted and untracked files count
EOF
  git checkout -q master
  aff 0 --base 'feat~1' <<'EOF'
result: none
base: feat~1
changed: 0 files
note: no commits ahead of feat~1; only uncommitted and untracked files count
EOF
}
test_aff_base_subfolder_and_linked_worktree() {
  aff_one; aff_put lib/a; aff_commit
  cd lib || exit 1; aff_lib_due 1
  git worktree add -q "$R.wt" -b side main; cd "$R.wt" || exit 1
  printf '[only]\npaths: *\npaths: */\ntests: t only\n' > strawhats.modules; aff_commit; aff_put fresh
  aff 0 <<'EOF'
result: all
base: main
changed: 2 files
why: the map itself changed or is not committed
module: only (all)
test: t only
EOF
}

test_aff_output_usage_and_bad_base() {
  aff_one
  local u="usage: strawhats affected [--base B]"
  aff_err "$u" extra; aff_err "$u" --nope; aff_err "$u" --base; aff_err "$u" --base ''; aff_err "$u" --base -x
  aff_err "$u" --base=main; aff_err "$u" --base main --base main
  aff_err "base not found: nope" --base nope
  aff_err "base not found: HEAD:lib" --base HEAD:lib
  cd "$R/.git" || exit 1; aff_err "not inside a git work tree"
  git clone -q --bare "$R" "$R.bare"; cd "$R.bare" || exit 1; aff_err "not inside a git work tree"
  mkdir "$R.plain"; cd "$R.plain" || exit 1; GIT_CEILING_DIRECTORIES="$TMP" aff_err "not inside a git work tree"
}
test_aff_output_none_and_help() {
  aff_one; aff 0 <<'EOF'
result: none
base: main
changed: 0 files
note: no commits ahead of main; only uncommitted and untracked files count
EOF
  run "$SH" --help; assert_has "strawhats affected [--base B]"
}
# a git that fails one chosen call: the FAIL_N-th call whose subcommand and arguments match FAIL_MATCH
aff_stub() {
  mkdir -p "$TMP/affstub"; REAL_GIT="$(command -v git)"; export REAL_GIT
  cat > "$TMP/affstub/git" <<'EOF'
#!/usr/bin/env bash
all="$*"; [[ "${1:-}" == -C ]] && all="${*:3}"
if [[ "$all" == $FAIL_MATCH ]]; then
  echo . >> "$FAIL_LOG"
  (( $(wc -l < "$FAIL_LOG") != FAIL_N )) || { echo "stub: boom" >&2; exit 128; }
fi
exec "$REAL_GIT" "$@"
EOF
  chmod +x "$TMP/affstub/git"
}
aff_failing() {   # <match> <n> <stderr text>
  : > "$TMP/aff.log"
  PATH="$TMP/affstub:$PATH" FAIL_MATCH="$1" FAIL_N="$2" FAIL_LOG="$TMP/aff.log" aff_err "$3"
  [[ "$(wc -l < "$TMP/aff.log")" -ge "$2" ]] || fail "the stub never failed call $2 of '$1'"
}
test_aff_output_each_git_failure() {
  aff_one; aff_put lib/a; aff_commit; aff_put lib/new; aff_stub
  aff_failing 'diff *' 1 "git failed: git diff"
  aff_failing 'diff *' 2 "git failed: git diff"
  aff_failing 'diff *' 3 "git failed: git diff"
  aff_failing 'ls-files *--others*' 1 "git failed: git ls-files"
  aff_failing 'merge-base *' 1 "git failed: git merge-base"
  # and every other call, one at a time
  : > "$TMP/aff.log"
  PATH="$TMP/affstub:$PATH" FAIL_MATCH='*' FAIL_N=0 FAIL_LOG="$TMP/aff.log" "$SH" affected >/dev/null || fail "stub run failed"
  local n total; total="$(wc -l < "$TMP/aff.log")"; (( total >= 10 )) || fail "only $total git calls seen"
  aff_failing '*' 1 "not inside a git work tree"
  for (( n = 2; n <= total; n++ )); do aff_failing '*' "$n" "git failed: git "; done
}

# two merge bases: feat keeps its own side of main's commit, main takes feat's
aff_criss() {   # <main commit date> <feat commit date>
  aff_one; git switch -q main; aff_put lib/a; git add -A; GIT_COMMITTER_DATE="$1" git commit -q -m x
  local x y; x="$(git rev-parse HEAD)"
  git switch -q feat; aff_put other/x; git add -A; GIT_COMMITTER_DATE="$2" git commit -q -m y; y="$(git rev-parse HEAD)"
  git merge -q -s ours -m ours "$x"; git switch -q main; git merge -q -m theirs "$y"; git switch -q feat
  [[ "$(git merge-base --all main feat | wc -l)" == 2 ]] || fail "fixture: not two merge bases"
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
module: lib (changed)
module: other (changed)
test: t lib
test: t other
EOF
}
test_aff_changes_criss_cross_feat_newer() { aff_criss "2020-01-01T00:00:00Z" "2021-01-01T00:00:00Z"; }
test_aff_changes_criss_cross_main_newer() { aff_criss "2021-01-01T00:00:00Z" "2020-01-01T00:00:00Z"; }
test_aff_changes_base_moved_ahead() {
  aff_one; git switch -q main; aff_put lib/a; aff_commit; git switch -q feat; aff_put other/x; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
module: other (changed)
test: t other
EOF
}
test_aff_changes_committed_then_undone_in_index_and_tree() {
  aff_one; aff_put lib/a; aff_commit; git checkout -q main -- lib/a; aff_lib_due 1
}
test_aff_changes_submodule_ignore_config() {
  aff_one; git init -q lib/sub; git -C lib/sub commit -q --allow-empty -m one
  git add lib/sub 2>/dev/null; git commit -q -m sub; git branch -q -f main HEAD
  git -C lib/sub commit -q --allow-empty -m two; git config diff.ignoreSubmodules all
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (changed)
test: t lib
EOF
}
test_aff_all_map_symlink() {
  aff_repo lib/a other/x <<'EOF'
[lib]
paths: lib/
tests: t lib
[other]
paths: other/
paths: cfg/
paths: strawhats.modules
tests: t other
EOF
  mkdir cfg; mv strawhats.modules cfg/map; ln -s cfg/map strawhats.modules; aff_commit; git branch -q -f main HEAD
  aff_put lib/a; aff_commit
  CHANGED="1 files" aff_all main "the map itself changed or is not committed"
}
test_aff_base_missing_commit_object() {
  aff_one; aff_put lib/a; aff_commit; git branch -q -f main HEAD
  mkdir -p .git/refs/remotes/origin; printf '%040d\n' 1 > .git/refs/remotes/origin/main
  aff_err "git failed: git cat-file"
}
test_aff_base_master_without_origin() {
  aff_one; git branch -q -m main master; git switch -q master
  aff_all none "no base branch found (pass --base <ref>)"
}
# a run whose BASE is $1, on branch crew with one commit, and no main to fall back to
aff_run() {
  aff_one; git branch -q trunk; git switch -q -c crew; aff_put lib/a; aff_commit; git branch -q -D main
  mkdir .strawhats; echo "$1" > .strawhats/BASE; echo crew > .strawhats/BRANCH; echo '/.strawhats/' >> .git/info/exclude
}
aff_run_due() {   # <base as printed>
  aff 0 <<EOF
result: affected
base: $1
changed: 1 files
module: lib (changed)
test: t lib
EOF
}
test_aff_base_run_base_origin_first() {
  aff_run trunk; git update-ref refs/remotes/origin/trunk trunk
  git branch -q -f trunk HEAD                                  # the local one would give "none"
  aff_run_due origin/trunk
}
test_aff_base_run_base_plain_ref() { aff_run v1; git tag v1 trunk; aff_run_due v1; }
test_aff_base_run_base_only_own_branches() {
  aff_run trunk; git switch -q -c crewx
  aff_all none "no base branch found (pass --base <ref>)"
}
test_aff_base_run_base_from_linked_worktree() {
  aff_run trunk; git worktree add -q "$R.wt" -b crew--dev; cd "$R.wt" || exit 1
  aff_run_due trunk
}
test_aff_uses_repeated_key() {
  aff_repo a/x b/x c/x <<'EOF'
[a]
paths: a/
tests: t a
uses: b
uses: c
[b]
paths: b/
tests: t b
[c]
paths: c/
paths: strawhats.modules
tests: t c
EOF
  aff_put b/x; aff_commit
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
module: a (uses b)
module: b (changed)
test: t a
test: t b
EOF
}
test_aff_paths_dot_and_backslash_are_literal() {
  aff_repo 'a.c' 'w\x' abc <<'EOF'
[lit]
paths: a.c
paths: w\x
tests: t lit
[meta]
paths: strawhats.modules
paths: abc
tests: t meta
EOF
  aff_put 'a.c'; aff_put 'w\x'
  aff 0 <<'EOF'
result: affected
base: main
changed: 2 files
note: no commits ahead of main; only uncommitted and untracked files count
module: lit (changed)
test: t lit
EOF
  git checkout -q .; aff_put abc
  aff 0 <<'EOF'
result: affected
base: main
changed: 1 files
note: no commits ahead of main; only uncommitted and untracked files count
module: meta (changed)
test: t meta
EOF
}
test_aff_all_exactly_ten_unmapped() {
  aff_one; local i want="result: all
base: main
changed: 10 files"
  for i in 01 02 03 04 05 06 07 08 09 10; do aff_put "u$i"; want+=$'\n'"why: unmapped file: u$i"; done
  want+="
note: no commits ahead of main; only uncommitted and untracked files count
module: lib (all)
module: other (all)
test: t lib
test: t other"
  aff 0 <<< "$want"
}
test_aff_output_unreadable_untracked_folder() {
  (( $(id -u) )) || return 0                                   # root can read anything
  aff_one; aff_put lib/locked/f; chmod 000 lib/locked; trap 'chmod 755 "$R/lib/locked"' EXIT
  aff_err "git failed: git ls-files"
}
test_aff_output_no_temp_files_left() {
  aff_one; aff_put lib/a; aff_commit; aff_stub
  mkdir "$R.tmp"
  TMPDIR="$R.tmp" "$SH" affected >/dev/null || fail "run failed"
  [[ -z "$(ls -A "$R.tmp")" ]] || fail "temp file left after success"
  TMPDIR="$R.tmp" aff_failing 'diff *' 2 "git failed: git diff"
  [[ -z "$(ls -A "$R.tmp")" ]] || fail "temp file left after a git failure"
}

# run files that select base $2 for branch $1, ignored by git unless a test force-adds them
aff_state() { mkdir -p .strawhats; printf '%s' "$1" > .strawhats/BRANCH; printf '%s' "$2" > .strawhats/BASE; echo '/.strawhats/' >> .git/info/exclude; }
aff_lib_on_main() {
  aff 0 "$@" <<'EOF'
result: affected
base: main
changed: 1 files
module: lib (changed)
test: t lib
EOF
}
test_aff_base_run_files_tracked_by_git() {
  aff_one; aff_put lib/a; aff_state feat @; git add -f .strawhats; aff_commit
  aff 0 <<'EOF'
result: all
base: main
changed: 3 files
why: unmapped file: .strawhats/BASE
why: unmapped file: .strawhats/BRANCH
module: lib (all)
module: other (all)
test: t lib
test: t other
EOF
}
test_aff_base_run_files_tracked_in_other_case() {
  aff_one; git switch -q main; aff_put .StrawHats/note; aff_commit; git switch -q -C feat
  aff_put lib/a; aff_commit; aff_state feat @
  aff_lib_on_main
}
test_aff_base_run_files_tracked_check_fails() {
  aff_one; aff_state feat main; aff_stub
  aff_failing '*ls-files *icase*' 1 "git failed: git "
}
test_aff_base_run_empty_branch_file_detached() {
  aff_one; aff_put lib/a; aff_commit; git checkout -q --detach; aff_state "" HEAD
  aff_lib_on_main
}
test_aff_base_run_empty_base_file() {
  aff_one; aff_put lib/a; aff_commit; aff_state feat ""
  aff_lib_on_main
}
test_aff_broken_double_star() {
  aff_repo src/a <<'EOF'
[api]
paths: src/**/*.ts
tests: t api
EOF
  aff 3 <<'EOF'
result: all
why: broken map: line 2: ** is not supported; end a folder with /
note: no usable module list; run the project's full test suite
EOF
}
aff_damaged_ref() {   # <ref file content>
  aff_one; git switch -q main; aff_put lib/a; aff_commit; git switch -q -C feat
  mkdir -p .git/refs/remotes/origin; printf '%s' "$1" > .git/refs/remotes/origin/main
  aff_err "git failed: git rev-parse"
}
test_aff_base_empty_ref_file() { aff_damaged_ref ""; }
test_aff_base_garbage_ref_file() { aff_damaged_ref "garbage"; }
test_aff_base_empty_run_base_ref_file() {
  aff_one; aff_state feat trunk; : > .git/refs/heads/trunk
  aff_err "git failed: git rev-parse"
}
test_aff_base_missing_refs_stay_quiet() {
  aff_one; aff_put lib/a; aff_commit; aff_state feat nosuch
  git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/gone
  aff_lib_on_main
  [[ -z "$ERR" ]] || fail "stderr: $ERR"
}
test_aff_base_branch_called_none() {
  aff_one; git branch -q none main; aff_put lib/a; aff_commit
  aff 0 --base none <<'EOF'
result: affected
base: none
changed: 1 files
module: lib (changed)
test: t lib
EOF
}

run_tests "${1:-}"
