#!/usr/bin/env bash
# PreToolUse guard (matcher: Bash). While a StrawHats run is running/waiting in the command's repo it denies
#   - `gh pr merge` (nothing is ever auto-merged; the user merges), and
#   - `git push` whose destination branch is protected (see `strawhats is-protected`; STRAWHATS_PROTECTED).
# Everywhere else it does nothing. Zero model tokens. Best effort against obfuscated shell: the CLI guard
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
common="$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
sd="$(dirname "$common")/.strawhats"
[[ -f "$sd/STATE" && "$(head -1 "$sd/STATE")" =~ ^(running|waiting)$ ]] || exit 0

SH="$(dirname "$0")/../bin/strawhats"
deny() { echo "strawhats guard-git: $1. Crew rule: nothing is merged or pushed into a protected branch; the user merges the PR." >&2; exit 2; }
protected() { (cd "$dir" && "$SH" is-protected "$1" >/dev/null 2>&1); }

dir="$cwd"
while IFS= read -r seg; do
  seg="${seg//[\'\"]/}"
  read -r -a w <<< "$seg"
  i=0; while (( i < ${#w[@]} )) && [[ "${w[i]}" == *=* ]]; do i=$((i + 1)); done   # leading VAR=value
  w=("${w[@]:i}")
  (( ${#w[@]} )) || continue
  case "${w[0]}" in
    cd)
      t="${w[1]:-}"; [[ "$t" == /* ]] || t="$dir/$t"; [[ -d "$t" ]] && dir="$(cd "$t" && pwd)";;
    gh)
      for ((j = 1; j + 1 < ${#w[@]}; j++)); do
        [[ "${w[j]}" == pr && "${w[j+1]}" == merge ]] && deny "'gh pr merge' is not allowed during a crew run"
      done;;
    git)
      gd="$dir"; j=1
      while (( j < ${#w[@]} )) && [[ "${w[j]}" == -* ]]; do                          # git global options
        case "${w[j]}" in -C) t="${w[j+1]:-}"; [[ "$t" == /* ]] || t="$gd/$t"; gd="$t"; j=$((j + 2));; -c) j=$((j + 2));; *) j=$((j + 1));; esac
      done
      [[ "${w[j]:-}" == push ]] || continue
      dir_saved="$dir"; dir="$gd"
      pos=(); for ((j = j + 1; j < ${#w[@]}; j++)); do [[ "${w[j]}" == -* ]] || pos+=("${w[j]}"); done
      refs=("${pos[@]:1}")                                                           # pos[0] is the remote
      (( ${#refs[@]} )) || refs=(HEAD)                                               # bare push: current branch
      for r in "${refs[@]}"; do
        r="${r#+}"; dst="${r##*:}"; [[ -n "$dst" ]] || dst="${r%%:*}"
        if [[ "$dst" == HEAD ]]; then dst="$(git -C "$dir" branch --show-current 2>/dev/null)"; fi
        [[ -n "$dst" ]] || continue
        protected "$dst" && deny "pushing to protected branch '$dst' is not allowed during a crew run"
      done
      dir="$dir_saved";;
  esac
done < <(sed 's/[;|&]/\n/g' <<<"$cmd")
exit 0
