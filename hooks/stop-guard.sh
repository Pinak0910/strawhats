#!/usr/bin/env bash
# Stop guard: keeps Luffy's session working while a StrawHats run is still "running".
# It never blocks other sessions, never blocks once the run is waiting/escalated/finished,
# and gives up after 2 blocks in a row with no progress (loop guard).
set -uo pipefail
input="$(cat)"
field() {
  if command -v jq >/dev/null; then jq -r ".$1 // empty" <<<"$input"
  else python3 -c "import json,sys; d=json.loads(sys.argv[1]); v=d.get('$1'); print('' if v is None else v)" "$input"; fi
}
cwd="$(field cwd)"; transcript="$(field transcript_path)"
[[ -n "$cwd" && -d "$cwd" ]] || exit 0
common="$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
sd="$(dirname "$common")/.strawhats"
[[ -f "$sd/STATE" ]] || exit 0
[[ "$(head -1 "$sd/STATE")" == running ]] || exit 0
(cd "$cwd" && "$(dirname "$0")/../bin/strawhats" active) >/dev/null 2>&1 || exit 0   # a stale (crashed) run never blocks
# only the session that started this run: its transcript holds the line `strawhats start` printed for this branch and base.
# The command's bare words are no proof: the skill texts contain them, so any chat that loads a skill would match.
branch="$(cat "$sd/BRANCH" 2>/dev/null)"; base="$(cat "$sd/BASE" 2>/dev/null)"
[[ -n "$branch" && -n "$base" ]] || exit 0
[[ -n "$transcript" && -f "$transcript" ]] && grep -qF "branch:       $branch (from $base)" "$transcript" || exit 0

# a member (not Luffy) with an open task (a start row with no later done row) is mid-work: allow this stop,
# but only if its last start/tick is younger than STRAWHATS_TASK_TTL_MIN (default 30): an abandoned task must not exempt forever
ttl="${STRAWHATS_TASK_TTL_MIN:-30}"; [[ "$ttl" =~ ^[0-9]+$ ]] && (( 10#$ttl > 0 )) || ttl=30
if [[ -f "$sd/TASKS.md" ]] && who="$(awk -F'|' -v now="$(date +%s)" -v ttl="$ttl" '
  { w=$4; e=$5; t=$2; gsub(/ /,"",w); gsub(/ /,"",e); gsub(/ /,"",t) }
  w=="luffy" { next }   # Luffy'"'"'s own run task never counts as "a member mid-work"
  e=="start" { open[w]=1; last[w]=t } e=="tick" && (w in open) { last[w]=t } e=="done" { delete open[w]; delete last[w] }
  END { for (k in open) if (now - last[k] >= 0 && now - last[k] < ttl*60) { print k; exit 0 } exit 1 }' "$sd/TASKS.md")"; then
  printf -- '- `%s` **stop-guard**: allowed stop, %s has an open task younger than %sm\n' "$(date '+%F %T')" "$who" "$ttl" >> "$sd/.stop-guard.log"
  exit 0
fi

# loop guard: count consecutive blocks; reset whenever STATUS.md shows progress
mark="$(stat -c %Y "$sd/STATUS.md" 2>/dev/null || stat -f %m "$sd/STATUS.md" 2>/dev/null || echo 0)"
last_mark=0; count=0
[[ -f "$sd/.stop-blocks" ]] && read -r last_mark count < "$sd/.stop-blocks"
[[ "$count" =~ ^[0-9]+$ ]] || count=0
[[ "$mark" != "$last_mark" ]] && count=0
if (( count >= 2 )); then
  printf -- '- `%s` **stop-guard**: allowed stop after 2 blocks with no progress\n' "$(date '+%F %T')" >> "$sd/.stop-guard.log"   # not STATUS.md: its mtime is the run's heartbeat
  rm -f "$sd/.stop-blocks"; exit 0
fi
echo "$mark $((count + 1))" > "$sd/.stop-blocks"
cat >&2 <<EOF
StrawHats run '$(cat "$sd/SLUG")' is still running (state: running). Luffy, don't stop yet.
Continue the run from where it is (see $sd/STATUS.md). The run may only end with one of:
  strawhats pr                      (all gates passed, PR opened)
  strawhats state done-local        (all gates passed, no remote/gh: finish locally)
  strawhats state escalated "why"   (3 failed rounds, ESCALATION.md written)
  strawhats state waiting "question" (you truly need your buddy, the user, to answer)
EOF
exit 2
