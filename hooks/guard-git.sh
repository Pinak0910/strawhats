#!/usr/bin/env bash
# PreToolUse guard (matcher: Bash). While a StrawHats run is running/waiting in the repo a command targets it denies
#   - `gh pr merge` (nothing is ever auto-merged; the user merges), and
#   - `git push` whose destination branch is protected (see `strawhats is-protected`; STRAWHATS_PROTECTED),
#     a glob refspec, or --all/--mirror.
# Everywhere else (other repos, no run) it does nothing. Zero model tokens. Best effort, a shell hook can't parse
# bash fully: quoted text and heredoc bodies are ignored, leading wrappers (if/then/env/sudo/...) are looked through. the CLI guard
# (strawhats merge/pr/start) stays the real rule. Deny = exit 2 with the reason on stderr.
set -uo pipefail
input="$(cat)"
field() {
  if command -v jq >/dev/null; then jq -r ".$1 // empty" <<<"$input" 2>/dev/null
  else python3 -c "import json,sys; d=json.loads(sys.argv[1]); v=d
for k in sys.argv[2].split('.'):
    v=(v or {}).get(k)
print('' if v is None else v)" "$input" "$1" 2>/dev/null; fi
}
cmd="$(field tool_input.command)"; cwd="$(field cwd)"
[[ -n "$cmd" && -n "$cwd" && -d "$cwd" ]] || exit 0

SH="$(dirname "$0")/../bin/strawhats"
deny() { echo "strawhats guard-git: $1. Crew rule: nothing is merged or pushed into a protected branch; the user merges the PR. (stale run? strawhats state aborted)" >&2; exit 2; }
protected() { (cd "$dir" && "$SH" is-protected "$1" >/dev/null 2>&1); }
# active <dir>: a run is running/waiting in the repo that contains <dir>
active() {
  local common sd
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  sd="$(dirname "$common")/.strawhats"
  [[ -f "$sd/STATE" && "$(head -1 "$sd/STATE")" =~ ^(running|waiting)$ ]]
}
# flatten: drop heredoc bodies, and turn ; | & ( ) newline inside quotes into spaces so only real separators split
flatten() {
  awk -v sq="'" '
    hd != "" { l = $0; sub(/^\t+/, "", l); if (l == hd) hd = ""; next }
    { print }
    match($0, "(^|[^<])<<-?[ \t]*[\"" sq "]?[A-Za-z_][A-Za-z0-9_]*") {
      t = substr($0, RSTART, RLENGTH); sub("^[^<]*<<-?[ \t]*[\"" sq "]?", "", t); hd = t }
  ' <<<"$1" | awk -v sq="'" 'BEGIN { RS = "\001"; ORS = "" } {
    n = length($0); q = ""; out = ""
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1)
      if (q == "" && (c == "\"" || c == sq)) q = c
      else if (q != "" && c == q) q = ""
      else if (q != "" && c ~ /[;|&()`\n]/) c = " "
      out = out c
    }
    print out }'
}
# strip_prefix: drop leading wrappers and VAR=value from the global array w
strip_prefix() {
  local again=1 wr=0
  while (( again && ${#w[@]} )); do
    again=0
    case "${w[0]}" in
      if|then|else|elif|while|until|do|time|'!'|'{') w=("${w[@]:1}"); again=1; wr=0;;
      env|command|sudo|exec|nohup) w=("${w[@]:1}"); again=1; wr=1;;
      *=*) w=("${w[@]:1}"); again=1;;
      -u|-g) if (( wr )); then w=("${w[@]:2}"); again=1; fi;;
      -*) if (( wr )); then w=("${w[@]:1}"); again=1; fi;;
    esac
  done
}

dir="$cwd"
while IFS= read -r seg; do
  seg="${seg//[\'\"]/}"
  read -r -a w <<< "$seg"
  strip_prefix
  (( ${#w[@]} )) || continue
  case "${w[0]}" in
    cd)
      t="${w[1]:-}"; [[ "$t" == /* ]] || t="$dir/$t"; [[ -d "$t" ]] && dir="$(cd "$t" && pwd)";;
    gh)
      j=1; while (( j < ${#w[@]} )) && [[ "${w[j]}" == -* ]]; do
        case "${w[j]}" in -R|--repo) j=$((j + 2));; *) j=$((j + 1));; esac
      done
      [[ "${w[j]:-}" == pr && "${w[j+1]:-}" == merge ]] && active "$dir" && deny "'gh pr merge' is not allowed during a crew run";;
    git)
      gd="$dir"; j=1
      while (( j < ${#w[@]} )) && [[ "${w[j]}" == -* ]]; do                          # git global options
        case "${w[j]}" in -C) t="${w[j+1]:-}"; [[ "$t" == /* ]] || t="$gd/$t"; gd="$t"; j=$((j + 2));; -c) j=$((j + 2));; *) j=$((j + 1));; esac
      done
      [[ "${w[j]:-}" == push ]] || continue
      active "$gd" || continue                                                       # judge the repo the push targets
      dir_saved="$dir"; dir="$gd"
      pos=(); for ((j = j + 1; j < ${#w[@]}; j++)); do
        case "${w[j]}" in --all|--mirror) deny "'git push ${w[j]}' is not allowed during a crew run";; -*) ;; *) pos+=("${w[j]}");; esac
      done
      refs=("${pos[@]:1}")                                                           # pos[0] is the remote
      (( ${#refs[@]} )) || refs=(HEAD)                                               # bare push: current branch
      for r in "${refs[@]}"; do
        r="${r#+}"; dst="${r##*:}"; [[ -n "$dst" ]] || dst="${r%%:*}"
        [[ "$r" != *[\*\?\[]* ]] || deny "glob refspec '$r' is not allowed during a crew run"
        if [[ "$dst" == HEAD ]]; then dst="$(git -C "$dir" branch --show-current 2>/dev/null)"; fi
        [[ -n "$dst" ]] || continue
        protected "$dst" && deny "pushing to protected branch '$dst' is not allowed during a crew run"
      done
      dir="$dir_saved";;
  esac
done < <(flatten "$cmd" | sed 's/[;|&()`]/\n/g')
exit 0
