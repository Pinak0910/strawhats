# strawhats map: the crew's code memory. Sourced by bin/strawhats for `map` only; needs die, in_git, member, exclude_crew.
# Only notes are stored, append-only, in <main checkout>/.strawhats/map/notes:
#   strawhats-map 1
#   epoch TAB hash TAB member TAB path TAB note TAB reason
# A note belongs to the exact bytes of a file (git hash-object), so it never looks current once the file changed.
# Note text and the search word reach awk through ENVIRON only.

MAP_FORMAT=1
MAP_LIMIT=6000      # bytes: the function list, and the index
FIND_LIMIT=3000     # bytes: names and notes, each
CALLS_USAGE="usage: strawhats map calls <function>"
CTL=$'[\001-\037\177]'
C1=$'\xc2['$'\x80'$'-\x9f'']'
MAP_LIB="${BASH_SOURCE[0]%/*}"

# shared awk: cleaning, the row parser, and size-capped output
MAP_AWK='
function ctl(s) { return s ~ /[\001-\037\177]/ || s ~ /\302[\200-\237]/ }
function cut(s, max,   rest) {                  # at most max bytes, never inside a UTF-8 character
  if (length(s) <= max) return s
  rest = substr(s, max + 1, 1); s = substr(s, 1, max)
  if (rest ~ /[\200-\277]/) sub(/[\300-\377][\200-\277]*$/, "", s)
  return s
}
function clean(s,   w, n, i, out) {             # stored text again: the file may be edited by hand
  gsub(/\302[\200-\237]/, "", s); gsub(/[\001-\037\177]/, "", s)
  n = split(s, w, " "); if (n > 40) n = 40
  for (i = 1; i <= n; i++) out = out (i > 1 ? " " : "") w[i]
  return cut(out, 400)
}
function row(   f, n) {                          # sets E H M P T from one stored row, or counts it as damaged
  n = split($0, f, "\t")
  if (n == 6 && f[1] ~ /^[0-9]+$/ && length(f[1]) <= 11 && f[2] ~ /^[0-9a-f]+$/ && (length(f[2]) == 40 || length(f[2]) == 64) \
      && f[3] ~ /^[a-z]+$/ && length(f[3]) <= 20 && f[4] != "" && f[4] !~ /^\// && ("/" f[4] "/") !~ /\/\.\.\// && !ctl(f[4])) {
    T = clean(f[5])
    if (T != "") { E = f[1]; H = f[2]; M = f[3]; P = f[4]; return 1 }
  }
  damaged++; return 0
}
function put(group, line) { rows[group, ++total[group]] = line }
function show(group, limit,   i, used) {        # prints whole lines while they fit; returns how many are left out
  for (i = 1; i <= total[group]; i++) {
    used += length(rows[group, i]) + 1
    if (used > limit) break
    print rows[group, i]
  }
  return total[group] - i + 1
}'

# ---------- context ----------
map_ctx() {
  in_git || die "not inside a git repository"
  MAP_COMMON="$(git rev-parse --path-format=absolute --git-common-dir)"
  # elsewhere (submodule, bare, separate git dir) the shared folder would land inside git's own files
  [[ "${MAP_COMMON##*/}" == .git ]] || die "no code map in a submodule, a bare repository or a separate git dir (git folder: $MAP_COMMON)"
  MAP_MAIN="${MAP_COMMON%/.git}"
  MAP_DIR="$MAP_MAIN/.strawhats/map"; NOTES="$MAP_DIR/notes"
  TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a worktree"
}

# map_linked_or_tracked: why this map cannot be trusted or written: it leads elsewhere, or came with the repository
map_linked_or_tracked() {
  local p tracked what
  for p in "$MAP_MAIN/.strawhats" "$MAP_DIR" "$NOTES"; do
    [[ ! -L "$p" ]] || { echo "$p is a symlink: remove it"; return 0; }
  done
  # a submodule is one entry, .strawhats itself: nothing under it is listed
  # any case: a disk that ignores case reads .Strawhats as .strawhats (literal pathspecs would switch the magic off)
  tracked="$(GIT_LITERAL_PATHSPECS=0 git -C "$MAP_MAIN" ls-files -- ':(icase).strawhats' 2>/dev/null)" || tracked=unknown
  if [[ "${tracked,,}" == .strawhats ]]; then what=".strawhats itself"
  else
    tracked="$(GIT_LITERAL_PATHSPECS=0 git -C "$MAP_MAIN" ls-files -- ':(icase).strawhats/map' 2>/dev/null)" || tracked=unknown
    what=.strawhats/map
  fi
  [[ -z "$tracked" ]] || echo "git tracks $what in $MAP_MAIN, so the notes came with the repository: ask the user"
}

# map_format: reads the notes file, once, into MAP_SNAP, and sets MAP_BAD to why it cannot be used (empty when it can,
# or does not exist yet). Everything after reads MAP_SNAP, so a write in between cannot mix two versions
map_format() {
  local first=""
  MAP_SNAP=""
  MAP_BAD="$(map_linked_or_tracked)"
  [[ -z "$MAP_BAD" && -e "$NOTES" ]] || return 0
  [[ ! -f "$NOTES" || ! -r "$NOTES" ]] || MAP_SNAP="$(tr -d '\000' < "$NOTES")"
  IFS= read -r first <<< "$MAP_SNAP" || true
  [[ "$first" != "strawhats-map $MAP_FORMAT" ]] || return 0
  if [[ "$first" =~ ^strawhats-map\ ([0-9]+)$ ]] && (( 10#${BASH_REMATCH[1]} > MAP_FORMAT )); then
    MAP_BAD="map format ${BASH_REMATCH[1]} is newer than this strawhats: update it"
  else
    MAP_BAD="the first line of $NOTES is not 'strawhats-map <number>'"
  fi
}
map_notes() { printf '%s\n' "$MAP_SNAP"; }

# ---------- files ----------
has_ctl() { [[ "$1" == *$CTL* || "$1" == *$C1* ]]; }

# map_resolve <path>: sets FTOP (its worktree) and FREL; or returns 1 with ERR
map_resolve() {
  local p="$1" dir=. base abs common rc=0
  ERR=""; base="$p"
  [[ -n "$p" ]] || { ERR="empty file path"; return 1; }
  has_ctl "$p" && { ERR="control characters in the path"; return 1; }
  [[ ! -L "$p" ]] || { ERR="$p: is a symlink (name the file it points to)"; return 1; }
  [[ -e "$p" ]] || { ERR="$p: no such file (notes on missing files: strawhats map)"; return 1; }
  [[ -f "$p" ]] || { ERR="$p: not a regular file"; return 1; }
  [[ -r "$p" ]] || { ERR="$p: not readable"; return 1; }
  if [[ "$p" == */* ]]; then dir="${p%/*}"; base="${p##*/}"; dir="${dir:-/}"; fi
  [[ "$dir" == /* ]] || dir="./$dir"
  # resolves symlinked folders; the trailing dot keeps a newline at the end of a folder name
  abs="$(cd -P -- "$dir" 2>/dev/null && pwd -P && echo .)" || { ERR="$p: cannot enter its folder"; return 1; }
  abs="${abs%$'\n.'}"
  has_ctl "$abs" && { ERR="control characters in the path"; return 1; }
  common="$(git -C "$abs" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  [[ "$common" == "$MAP_COMMON" ]] || { ERR="$p: not in this repository"; return 1; }
  FTOP="$(git -C "$abs" rev-parse --show-toplevel 2>/dev/null)" || { ERR="$p: not in a worktree"; return 1; }
  [[ "$abs/" == "$FTOP/"* ]] || { ERR="$p: not in a worktree"; return 1; }
  FREL="$abs/$base"; FREL="${FREL#"$FTOP"/}"
  git -C "$FTOP" check-ignore -q -- "./$FREL" 2>/dev/null || rc=$?
  case "$rc" in
    0) ERR="$p: git ignores it"; return 1;;
    1) return 0;;
    *) ERR="$p: git cannot tell whether it is ignored"; return 1;;
  esac
}
file_hash() { git -C "$FTOP" hash-object --no-filters -- "./$FREL"; }

# map_keep: NUL paths relative to the current folder (a worktree top) -> "./path" lines of the ones safe to read:
# no control characters (a newline would forge a second path), regular, readable, not a symlink, and no folder
# on the way that is a symlink or another repository
map_keep() {
  local p d
  tr '\n\0' '\001\n' | while IFS= read -r p; do
    [[ -n "$p" && -f "$p" && ! -L "$p" && -r "$p" ]] || continue
    has_ctl "$p" && continue
    d="$p"
    while [[ "$d" == */* ]]; do
      d="${d%/*}"
      [[ ! -L "$d" && ! -e "$d/.git" ]] || continue 2
    done
    printf './%s\n' "$p"
  done
}

# map_unread: NUL paths (as for map_keep) -> the ones nobody searches: unreadable, a nested repository or
# submodule, or a symlink that leaves this repository
map_unread() {
  local p top
  top="$(pwd -P)" || return 1
  tr '\n\0' '\001\n' | while IFS= read -r p; do
    p="${p%/}"
    if [[ -L "$p" ]]; then
      [[ "$(readlink -f -- "$p" 2>/dev/null)" != "$top"/* ]] || continue
    elif [[ -f "$p" ]]; then
      [[ ! -r "$p" ]] || continue
    elif [[ ! -d "$p" ]]; then continue
    fi
    printf '%s\n' "$p"
  done
}

# drop_ignored: "./path" lines -> the ones git does not ignore
drop_ignored() {
  local list ignored rc=0 p
  list="$(cat)"; [[ -n "$list" ]] || return 0
  ignored="$(printf '%s\n' "$list" | tr '\n' '\0' | git check-ignore -z --stdin 2>/dev/null | tr '\0' '\n')" || rc=$?
  if (( rc > 1 )); then     # one odd path fails the whole batch: ask one by one, refusing what errs
    printf '%s\n' "$list" | while IFS= read -r p; do
      rc=0; git check-ignore -q -- "$p" 2>/dev/null || rc=$?
      (( rc != 1 )) || printf '%s\n' "$p"
    done
  else
    printf '%s\n' "$list" | grep -vxF -f <(printf '%s\n' "$ignored") || true
  fi
}

# map_resolved: how the notes apply to this worktree. Lines "rank TAB state TAB path TAB copies TAB note", sorted:
# OLD first (those need work), then one per current version, then gone; "9 TAB damaged TAB n" when rows were skipped
map_resolved() (
  cd "$TOP" || exit 1
  list="$({
      awk "$MAP_AWK"' FNR > 1 && row() { print P }' <(map_notes) | tr '\n' '\0'
      git ls-files -s -z | tr '\n\0' '\001\n' | awk "$MAP_AWK"'
        FILENAME != "-" { if (FNR > 1 && row()) noted[H]; next }
        { tab = index($0, "\t"); split($0, a, " "); if (a[2] in noted) print substr($0, tab + 1) }' <(map_notes) - | tr '\n' '\0'
    } | map_keep | sort -u | drop_ignored)"
  hashes=""
  [[ -z "$list" ]] || hashes="$(printf '%s\n' "$list" | git hash-object --no-filters --stdin-paths)"
  paste <(printf '%s\n' "$list") <(printf '%s\n' "$hashes") | awk "$MAP_AWK"'
    FILENAME != "-" {
      if (FNR > 1 && row()) { if (!(P in last)) noted[++nn] = P; last[P] = H; ptext[P] = T; htext[H] = T; hpath[H] = P }
      next
    }
    split($0, a, "\t") == 2 {
      q = substr(a[1], 3); h = a[2]; have[q]
      if (h in htext) {
        if (!(h in first)) { first[h] = q; seen[++ns] = h }
        copies[h]++
        if (q == hpath[h]) own[h] = q
      } else if (q in last) print "1\tOLD\t" q "\t0\t" ptext[q]
    }
    END {
      for (i = 1; i <= ns; i++) { h = seen[i]; print "2\tcurrent\t" ((h in own) ? own[h] : first[h]) "\t" copies[h] - 1 "\t" htext[h] }
      for (i = 1; i <= nn; i++) { q = noted[i]; if (!(q in have) && !(last[q] in first)) print "3\tgone\t" q "\t0\t" ptext[q] }
      if (damaged) print "9\tdamaged\t" damaged
    }' <(map_notes) - | sort -t $'\t' -k1,1 -k3,3
)

# ---------- commands ----------
map_index() {
  map_format
  if [[ -n "$MAP_BAD" ]]; then echo "note: not readable ($MAP_BAD)"; return 0; fi
  local out
  out="$(map_resolved)"
  printf '%s\n' "$out" | LIMIT="$MAP_LIMIT" awk -F '\t' "$MAP_AWK"'
    $2 == "damaged" { bad = $3; next }
    NF >= 5 { count[$2]++; put("all", $2 " " $3 ($4 > 0 ? " (+" $4 " same contents)" : "") ": " $5) }
    END {
      if (!total["all"]) print "map: empty (normal: notes are added while working)"
      else {
        printf "map: %d current, %d OLD, %d gone (file not in this worktree)\n", count["current"], count["OLD"], count["gone"]
        left = show("all", ENVIRON["LIMIT"] - 300)
        if (left > 0) print "cut: " left " more notes (see them with: strawhats map find <word>, or strawhats map <file>)"
      }
      if (bad) print bad " damaged rows skipped"
    }'
}

map_file() {
  map_resolve "$1" || die "$ERR"
  local abs="$FTOP/$FREL" bytes lines hit="" state="" epoch who path text date="" from="" scan
  bytes=$(( $(wc -c < "$abs") ))
  lines="$(awk 'END { print NR }' < "$abs")"
  echo "file: $abs ($bytes bytes, $lines lines)"
  map_format
  if [[ -n "$MAP_BAD" ]]; then
    echo "note: not readable ($MAP_BAD)"
  else
    hit="$(H_NOW="$(file_hash)" P_NOW="$FREL" awk "$MAP_AWK"'
      FNR > 1 && row() {
        if (H "" == ENVIRON["H_NOW"]) cur = E "\t" M "\t" P "\t" T
        if (P "" == ENVIRON["P_NOW"]) old = E "\t" M "\t" P "\t" T
      }
      END { if (cur != "") print "current\t" cur; else if (old != "") print "OLD\t" old }' <(map_notes))"
    if [[ -z "$hit" ]]; then
      echo "note: none"
    else
      IFS=$'\t' read -r state epoch who path text <<< "$hit"
      date="$(date -d "@$epoch" +%F 2>/dev/null || date -r "$epoch" +%F 2>/dev/null || echo "unknown date")"
      [[ "$path" == "$FREL" ]] || from=", written for $path"      # never for OLD: that row is found by path
      if [[ "$state" == current ]]; then echo "note (current, $who $date$from): $text"
      else echo "note (OLD, $who $date, the file changed since): $text"; fi
    fi
  fi
  scan="$(awk -f "$MAP_LIB/scan.awk" "$abs")" || die "could not list the functions of $FREL"
  printf '%s\n' "$scan" | LIMIT="$MAP_LIMIT" awk -F '\t' "$MAP_AWK"'
    NF < 3 { next }
    $2 == 0 { lang = $3; next }
    { put("fn", $2 " " cut($3, 80)); at[total["fn"]] = $2 }
    END {
      if (lang == "") { print "functions: not listed for this file type"; exit }
      print "functions (" lang ", " total["fn"] + 0 "):"
      left = show("fn", ENVIRON["LIMIT"] - 200)
      if (left > 0) print "cut: " left " more functions, from line " at[total["fn"] - left + 1] " on (read the file from there, or: strawhats map find <word>)"
    }'
}

map_find() {
  local word="$1" piece found="" names="" notes=""
  (( ${#word} >= 2 && ${#word} <= 100 )) || die "search word must be 2 to 100 bytes (this one is ${#word})"
  has_ctl "$word" && die "control characters in the search word"
  map_format
  # git grep only narrows the files: the last identifier in the word ("Store.Get" -> Get), then names are matched here
  if [[ "$word" =~ ([A-Za-z0-9_\$]+)[^A-Za-z0-9_\$]*$ ]]; then piece="${BASH_REMATCH[1]}"; else piece="$word"; fi
  found="$(
    cd "$TOP" || exit 1
    { git grep -l -z -i -F -I --no-color --untracked --no-recurse-submodules -e "$piece" || [[ $? == 1 ]]; } \
      | map_keep | tr '\n' '\0' | xargs -0 awk -f "$MAP_LIB/scan.awk"
  )" || die "search failed"
  names="$(printf '%s\n' "$found" | W="$word" LIMIT="$FIND_LIMIT" awk -F '\t' "$MAP_AWK"'
    BEGIN { w = tolower(ENVIRON["W"]) }
    NF >= 3 && $2 != 0 && index(tolower($3), w) { put("n", substr($1, 3) ":" $2 " " cut($3, 80)) }
    END {
      left = show("n", ENVIRON["LIMIT"] - 100)
      if (left > 0) print "cut: " left " more names (use a longer or more exact word)"
    }')"
  if [[ -n "$MAP_BAD" ]]; then
    notes="note: not readable ($MAP_BAD)"
  else
    notes="$(map_resolved)"
    notes="$(printf '%s\n' "$notes" | W="$word" LIMIT="$FIND_LIMIT" awk -F '\t' "$MAP_AWK"'
      BEGIN { w = tolower(ENVIRON["W"]) }
      NF >= 5 && (index(tolower($3), w) || index(tolower($5), w)) { put("t", "note (" $2 ") " $3 ": " $5) }
      END {
        left = show("t", ENVIRON["LIMIT"] - 100)
        if (left > 0) print "cut: " left " more notes (use a longer or more exact word)"
      }')"
  fi
  [[ -z "$names" ]] || printf '%s\n' "$names"
  [[ -z "$notes" ]] || printf '%s\n' "$notes"
  [[ -n "$names" || ( -n "$notes" && -z "$MAP_BAD" ) ]] || echo "nothing found"
}

# ---------- calls ----------
# map_calls <function>: who calls it and what it calls, searched now; nothing is stored. scan.awk finds the
# definitions, git grep narrows the files, links.awk classifies the matches, the last awk prints. A second links.awk
# run (DYN=1) reads every known file for calls through a run-time value, which no name search can find.
# Limits: callers 4,000 bytes, calls 2,000, definitions and unresolved calls 1,000; sure sorts first, so maybe is cut first
map_calls() {
  local name="${1#class }" w all found targets raw kept files unread skipped held blobs missing notread rows="" shebang re unsearched="" p k line godef isfile="" callers callees skips dynfiles dyn="" big="" oversize="" dynfail=""
  [[ -n "$name" ]] && (( ${#name} <= 100 )) && ! has_ctl "$name" || die "$CALLS_USAGE"
  [[ "$name" != *.go ]] || die "map calls does not read Go: give a function name, not a file"
  # asked before leaving the caller's folder; refused below only when no function has the name
  [[ ! -f "$name" ]] || isfile=1
  cd "$TOP" || die "cannot enter $TOP"
  MAP_DEFS=""
  trap '[[ -z "$MAP_DEFS" ]] || rm -f "$MAP_DEFS"' EXIT
  trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  MAP_DEFS="$(mktemp "${TMPDIR:-/tmp}/strawhats-calls.XXXXXX")" || die "cannot create a temporary file"

  # sort -u: an unmerged path is listed once per stage
  all="$(git ls-files -z --cached --others --exclude-standard | map_keep | sort -u)" || die "search failed"
  found="$(printf '%s\n' "$all" | tr '\n' '\0' | xargs -0 awk -f "$MAP_LIB/scan.awk")" || die "search failed"
  # line-0 rows give a file's language; Go definitions are kept out of what links.awk reads
  printf '%s\n' "$found" | awk -F '\t' '$2 == 0 { lang[$1] = $3 } NF >= 3 && lang[$1] != "go"' > "$MAP_DEFS" || die "search failed"
  # a Bash name is taken whole; elsewhere "exports.run" searches for "run"
  w="$(W="$name" awk -F '\t' '$2 == 0 { lang[$1] = $3; next } lang[$1] == "sh" && $3 == ENVIRON["W"] { hit = 1 }
    END { n = ENVIRON["W"]; if (!hit) sub(/.*\./, "", n); print n }' "$MAP_DEFS")" || die "search failed"
  [[ -n "$w" ]] || die "$CALLS_USAGE"
  targets="$(printf '%s\n' "$found" | W="$w" awk -F '\t' '
    BEGIN { w = ENVIRON["W"] }
    NF < 3 { next }
    $2 == 0 { lang[$1] = $3; next }
    { n = $3; sub(/^class /, "", n)
      if (n == w || (lang[$1] != "sh" && substr(n, length(n) - length(w)) == "." w))
        print (lang[$1] == "go" ? "go" : "def") "\t" $1 "\t" $2 "\t" $3 }' | sort -t $'\t' -k1,1 -k2,2 -k3,3n)" || die "search failed"
  [[ -z "$isfile" || ( "$name" == "$w" && -n "$targets" ) || $'\n'"$targets"$'\n' == *$'\t'"$name"$'\n'* ]] \
    || die "give a function name, not a file"

  # -a, not -I: a file marked -diff or binary, or holding a NUL, can still hold a caller.
  # Twice: --untracked skips a tracked file that .gitignore matches
  local grep=(git grep -l -z -w -F -a --no-color --no-recurse-submodules)
  raw="$({ { "${grep[@]}" --untracked -e "$w" || [[ $? == 1 ]]; } && { "${grep[@]}" -e "$w" || [[ $? == 1 ]]; }; } \
    | tr '\n\0' '\001\n' | sort -u)" || die "search failed"
  kept="$(printf '%s\n' "$raw" | tr '\n\001' '\0\n' | map_keep)" || die "search failed"
  # git grep says nothing about these, so they are named whether or not they hold the name
  unread="$(git ls-files -z --cached --others --exclude-standard | map_unread | sort -u)" || die "search failed"
  # outside a sparse checkout there is no file to read: the index says which hold the name (all, if it cannot)
  skipped="$(git ls-files -t -z | tr '\n\0' '\001\n' | sed -n 's/^S //p')" || die "search failed"
  if [[ -n "$skipped" ]]; then
    # git grep leaves out a blob that a partial clone lacks: those files are named too, and nothing is fetched
    blobs="$(git ls-files -t -s -z | tr '\n\0' '\001\n' | sed -n 's/^S 1[02][0-7]* \([0-9a-f]*\) [0-3]\t/\1 /p')" || die "search failed"
    missing="$(printf '%s\n' "$blobs" | awk 'NF { print $1 }' | GIT_NO_LAZY_FETCH=1 git cat-file --batch-check)" || die "search failed"
    # the second run reads the disk only: count the files of its languages that are not on it, by extension or, for
    # a blob that is here, by the "#!" of its first line
    re='^#![[:space:]]*([^[:space:]]*/)?(env[[:space:]]+((-[^[:space:]]*|[^[:space:]]*=[^[:space:]]*)[[:space:]]+)*([^[:space:]]*/)?)?((ba|da|z|k|a)?sh|python[0-9.]*|node(js)?)([[:space:]]|$)'
    shebang="$({ GIT_NO_LAZY_FETCH=1 git grep --cached -z -n -a --no-color --no-recurse-submodules -e '^#!' 2>/dev/null || [[ $? == 1 ]]; } \
      | while IFS= read -r -d '' p && IFS= read -r -d '' k && IFS= read -r line; do
          if [[ "$k" == 1 && "$line" =~ $re ]]; then printf '%s\n' "${p//$'\n'/$'\001'}"; fi
        done)" || die "search failed"
    unsearched="$(printf '%s\n' "$blobs" | while IFS= read -r p; do
        p="${p#* }"
        if [[ -n "$p" && ! -e "${p//$'\001'/$'\n'}" ]]; then printf '%s\n' "$p"; fi
      done | awk 'FILENAME == ARGV[1] { sh[$0]; next }
        /\.(sh|bash|py|pyi|js|jsx|mjs|cjs|ts|tsx|mts|cts)$/ || (!/\.go$/ && $0 in sh) { n++ }
        END { if (n) print n }' <(printf '%s\n' "$shebang") -)" || die "search failed"
    # git's "unable to read" for those blobs is dropped, as their files are named; anything else it says is kept
    held="$({ { GIT_NO_LAZY_FETCH=1 "${grep[@]}" --cached -e "$w" 2>&1 >&3 || [[ $? == 1 ]]; } \
      | awk 'FILENAME == ARGV[1] { if ($2 == "missing") gone["unable to read " $1]; next }
          # a path with a newline spreads one message over several lines: kept or dropped whole
          msg == "" && !/^error: \047/ { print; next }
          { msg = msg (msg == "" ? "" : "\n") $0 }
          match($0, /unable to read [0-9a-f]+$/) { if (!(substr($0, RSTART) in gone)) print msg; msg = "" }
          END { if (msg != "") print msg }' <(printf '%s\n' "$missing") - >&2; } 3>&1 \
      | tr '\n\0' '\001\n')" || held="$skipped"
    held+=$'\n'"$(awk 'FILENAME == ARGV[1] { if ($2 == "missing") gone[$1]; next }
      $1 in gone { print substr($0, index($0, " ") + 1) }' <(printf '%s\n' "$missing") <(printf '%s\n' "$blobs"))" || die "search failed"
    skipped="$(awk 'FILENAME == ARGV[1] { held[$0]; next } $0 in held' <(printf '%s\n' "$held") <(printf '%s\n' "$skipped"))" \
      || die "search failed"
  fi
  # read: safe, and in a language links.awk knows; every other file with a match is named
  files="$(awk -F '\t' 'FILENAME == ARGV[1] { if ($2 == 0) known[$1]; next } $0 in known' "$MAP_DEFS" <(printf '%s\n' "$kept"))" || die "search failed"
  notread="$(awk 'FILENAME == ARGV[1] { read[$0]; next }
    $0 != "" && !(("./" $0) in read) {
      if (++n <= 3) { p = $0; gsub(/[\001-\037\177]/, "?", p); out = out (n > 1 ? ", " : "") substr(p, 1, 80) } }
    END { if (n) print "not read: " out (n > 3 ? " (+" n - 3 " files)" : "") }' \
    <(printf '%s\n' "$files") <(printf '%s\n%s\n%s\n' "$raw" "$unread" "$skipped" | awk '!seen[$0]++'))" || die "search failed"
  [[ -z "$files" ]] \
    || rows="$(printf '%s\n' "$files" | tr '\n' '\0' | DYN= W="$w" xargs -0 awk -f "$MAP_LIB/links.awk" "$MAP_DEFS" | tr -d '\000')" \
    || die "search failed"

  if [[ -z "$rows" && $'\n'"$targets" != *$'\n'def$'\t'* ]]; then
    godef="$(awk -F '\t' '$1 == "go" { print substr($2, 3) ":" $3; exit }' <<< "$targets")" || die "search failed"
    [[ -z "$godef" ]] || die "$name is defined only in Go ($godef): map calls does not read Go"
    die "no function called $name in Bash, Python or JS/TS files${notread:+; $notread} (exact case; try: strawhats map find $name)"
  fi

  # calls through a run-time value. This run reads whole files whatever the name, so files over 1,000,000 bytes are
  # left out of it and counted. A failure keeps the callers, says so below and ends with a status that is not 0
  dynfiles="$(awk -F '\t' '$2 == 0 { print $1 }' "$MAP_DEFS")" || die "search failed"
  if [[ -n "$dynfiles" ]]; then
    # one find per batch of paths, not one process per file; each path starts with "./", so none reads as an option
    if big="$(printf '%s\n' "$dynfiles" | tr '\n' '\0' | xargs -0 sh -c 'find "$@" -prune -type f -size +1000000c' sh)"; then
      oversize="$(printf '%s\n' "$big" | awk 'length { n++ } END { if (n) print n }')" || die "search failed"
      dynfiles="$(awk 'FILENAME == ARGV[1] { big[$0]; next } !($0 in big)' <(printf '%s\n' "$big") <(printf '%s\n' "$dynfiles"))" \
        || die "search failed"
      [[ -z "$dynfiles" ]] \
        || dyn="$(printf '%s\n' "$dynfiles" | tr '\n' '\0' | DYN=1 W= xargs -0 awk -f "$MAP_LIB/links.awk" "$MAP_DEFS" | tr -d '\000')" \
        || { dyn=""; dynfail=1; }
    else
      dynfail=1
    fi
  fi
  # order: rows that are not caps only; then files that hold or define the name, then a defining file's folder and its
  # parents, then the rest; then path and line
  [[ -z "$dyn" ]] || dyn="$(awk -F '\t' '
    FILENAME == ARGV[1] { holds[$0]; next }
    FILENAME == ARGV[2] { if ($1 == "def") { holds[$2]; d = $2; while (sub(/\/[^\/]*$/, "", d)) near[d] }; next }
    $1 == "dyn" { d = $2; sub(/\/[^\/]*$/, "", d); print $6 "\t" ($2 in holds ? 0 : d in near ? 1 : 2) "\t" $0 }' \
    <(printf '%s\n' "$files") <(printf '%s\n' "$targets") <(printf '%s\n' "$dyn") \
    | sort -t $'\t' -k1,1n -k2,2n -k4,4 -k5,5n | cut -f3-)" || die "search failed"

  # sorted before anything is printed: a failure here must not read as "none found"
  callers="$(printf '%s\n' "$rows" | { grep '^caller' || [[ $? == 1 ]]; } | sort -t $'\t' -k2,2r -k3,3 -k4,4n)" \
    || die "search failed"
  callees="$(printf '%s\n' "$rows" | { grep '^callee' || [[ $? == 1 ]]; } | sort -t $'\t' -k2,2r -k3,3 -k6,6n)" \
    || die "search failed"
  skips="$(printf '%s\n' "$rows" | { grep '^skip' || [[ $? == 1 ]]; })" || die "search failed"

  {
    printf '%s\n' "$targets" "$callers" "$callees" "$skips" "$dyn"
  } | NAME="$name" W="$w" NOTREAD="$notread" UNSEARCHED="$unsearched" OVERSIZE="$oversize" DYNFAIL="$dynfail" awk -F '\t' "$MAP_AWK"'
    function path(p) { sub(/^\.\//, "", p); return p }
    function counts(s, m) { return "(" s + 0 " sure, " m + 0 " maybe):" }
    function more(n, what) { cuts = cuts (cuts == "" ? "" : ", ") n " more " what }
    $1 == "def" { put("d", "defined: " path($2) ":" $3 " " cut($4, 80)); at[total["d"]] = path($2) ":" $3 }
    $1 == "go" { if (ingo == "") ingo = path($2) ":" $3 }
    $1 == "caller" {
      put("c", $2 " " path($3) ":" $4 " in " $5 ($2 == "maybe" ? ": " $6 : ""))
      if ($2 == "sure") csure++
    }
    $1 == "callee" {
      t = path($3); put(t, $2 " " $4 " " path($5) " (line " $6 ")")
      if ($2 == "sure") sure[t]++
    }
    $1 == "skip" { skip[$2] += $4 }
    $1 == "dyn" { put("u", "  " path($2) ":" $3 " in " $4 ": " $5); ufile[total["u"]] = path($2) }
    END {
      print "calls: " ENVIRON["NAME"]
      nd = total["d"] + 0
      if (!nd) print "defined: not found in Bash, Python or JS/TS files" (ingo == "" ? "" : " (defined in Go: " ingo ")")
      else if ((left = show("d", 1000)) > 0) more(left, "definitions")

      nc = total["c"] + 0; nu = total["u"] + 0
      if (!nc) print "callers: none found. This can miss some: calls by a name built at run time or held in a variable or attribute, a default import under another name, or files not read. Check before you change or delete it." (nu ? " See unresolved calls below." : "")
      else {
        print "callers " counts(csure, nc - csure)
        if ((left = show("c", 4000)) > 0) {
          s = csure - (nc - left); more(left, "callers (" (s > 0 ? s : 0) " sure)")
        }
      }

      # calls through a value: no name to go by, so never sure or maybe. The cut ones are counted per file
      if (nu) {
        print "unresolved calls (" nu "), not known to call " ENVIRON["NAME"] "; calls through attributes and some other forms are not shown:"
        if ((left = show("u", 1000)) > 0) {
          for (j = nu - left + 1; j <= nu; j++) if (!(ufile[j] in per)) { per[ufile[j]] = 0; order[++nf] = ufile[j] }
          for (j = nu - left + 1; j <= nu; j++) per[ufile[j]]++
          line = ""
          for (j = 1; j <= nf && j <= 8; j++) line = line (j > 1 ? ", " : "") cut(order[j], 80) " (" per[order[j]] ")"
          for (; j <= nf; j++) other += per[order[j]]
          if (nf > 8) line = line ", +" nf - 8 " files (" other ")"
          print "  cut: " left " more in: " line
        }
      }

      if (ENVIRON["DYNFAIL"] != "") print "unresolved calls could not be read: the search for them failed"
      if (ENVIRON["OVERSIZE"] != "")
        print "not searched for unresolved calls, over 1,000,000 bytes: " ENVIRON["OVERSIZE"] " Bash, Python or JS/TS files"
      if (ENVIRON["UNSEARCHED"] != "")
        print "not searched for unresolved calls, outside the sparse checkout: " ENVIRON["UNSEARCHED"] " Bash, Python or JS/TS files"

      # one budget for every block; with several definitions the block headings spend it too
      room = 2000
      for (i = 1; i <= nd; i++) {
        t = at[i]; n = total[t] + 0; s = sure[t] + 0
        head = (nd > 1 ? "calls from " t : "calls") (n ? " " counts(s, n - s) : ": none found")
        if (nd > 1) room -= length(head) + 1
        if (room >= 0) print head
        else unshown++
        shown = 0
        for (j = 1; j <= n && room >= 0; j++) {
          room -= length(rows[t, j]) + 1
          if (room >= 0) { print rows[t, j]; shown++ }
        }
        lost += n - shown; lsure += (s > shown ? s - shown : 0)
      }
      if (lost) more(lost, "calls (" lsure + 0 " sure)")
      if (unshown) more(unshown, "calls headings")

      if (skip["comment"]) left_out = skip["comment"] " in whole-line comments"
      if (skip["variable"]) left_out = left_out (left_out == "" ? "" : ", ") skip["variable"] " shell variables"
      if (left_out != "") left_out = "not listed: " left_out
      if (ENVIRON["NOTREAD"] != "") left_out = left_out (left_out == "" ? "" : "; ") ENVIRON["NOTREAD"]
      if (left_out != "") print left_out
      if (cuts != "") {
        q = ENVIRON["W"]; gsub(/\047/, "\047\\\\\047\047", q)
        g = "git grep -nwFa"; e = " -e \047" q "\047 -- :/"
        print "cut: " cuts "; see all with: " g e "; " g " --untracked" e
      }
    }' || die "search failed"
  [[ -z "$dynfail" ]] || return 1
}

# ---------- writing ----------
# note_clean <text>: sets CLEAN (single spaces), or ERR with the measured size
note_clean() {
  local t="${1//$'\t'/ }" w=()
  ERR=""
  read -r -a w <<< "$t" || true
  CLEAN="${w[*]-}"
  if has_ctl "$CLEAN"; then ERR="has control characters"
  elif (( ${#w[@]} == 0 )); then ERR="is empty"
  elif (( ${#w[@]} > 40 )); then ERR="has ${#w[@]} words (at most 40)"
  elif (( ${#CLEAN} > 400 )); then ERR="has ${#CLEAN} bytes (at most 400)"
  fi
  [[ -z "$ERR" ]]
}

# map_lock: one writer at a time, never broken automatically. The lock is a file made by bash itself with
# noclobber (an exclusive create): not `mkdir`, which lets two callers both succeed with uutils coreutils
map_lock() {
  local lock="$MAP_DIR/lock" i=0 stop=0
  # until the lock is held and its cleanup set, a signal is only recorded: no gap in which it leaves the lock behind
  trap 'stop=129' HUP; trap 'stop=130' INT; trap 'stop=143' TERM
  set -C
  until { true > "$lock"; } 2>/dev/null; do     # no subshell: it could outlive a killed writer and still lock
    (( ! stop )) || exit "$stop"
    if (( ++i > 50 )); then
      [[ -e "$lock" ]] || die "cannot create $lock; nothing was written"
      die "the map is locked; nothing was written. If no strawhats map is running: rm '$lock'"
    fi
    sleep 0.1
  done
  # only now, holding it: a refused writer must never remove another writer's lock
  MAP_TMP="$NOTES.tmp"; MAP_LOCK="$lock"
  trap 'rm -f "$MAP_TMP" "$MAP_LOCK"' EXIT
  set +C
  trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  (( ! stop )) || exit "$stop"
}

map_note() {
  local who line first="" wait="${STRAWHATS_NOTE_WAIT:-30}" rc=0 n=0 i=-1 errors=() paths=() starts=() texts=() reasons=()
  who="$(member "$1")"
  [[ ! -t 0 ]] || die "notes are read from stdin: strawhats map note $who <<'NOTES' ... NOTES"
  # an open stdin that nobody writes to would wait forever: only the first byte has a time limit
  # read refuses a huge number and would then wait with no limit
  [[ "$wait" =~ ^[1-9][0-9]{0,4}$ ]] || wait=30
  IFS= read -r -d '' -N 1 -t "$wait" first || rc=$?
  (( rc <= 128 )) || die "no notes on stdin after ${wait}s: strawhats map note $who <<'NOTES' ... NOTES"
  # the first byte goes back in front of line 1; no child process reads stdin, so none outlives a killed call
  [[ "$first" != $'\n' ]] || { n=1; first=""; }
  while IFS= read -r line || [[ -n "$first$line" ]]; do
    n=$((n + 1)); line="$first$line"; first=""; line="${line%$'\r'}"
    [[ ! "$line" =~ ^[[:space:]]*$ ]] || continue
    case "$line" in
      "file: "*) i=$((i + 1)); paths[i]="${line#file: }"; starts[i]=$n; texts[i]=""; reasons[i]="";;
      "note: "*|"replace: "*)
        if (( i < 0 )); then errors+=("line $n: ${line%%:*}: before any file:"); continue; fi
        # "=" marks a line as seen, so an empty value is not a missing one
        if [[ "$line" == note:* ]]; then
          [[ -z "${texts[i]}" ]] || errors+=("line $n: a second note: for this file (a note is one line)")
          texts[i]="=${line#note: }"
        else
          [[ -z "${reasons[i]}" ]] || errors+=("line $n: a second replace: for this file")
          reasons[i]="=${line#replace: }"
        fi;;
      *) errors+=("line $n: must start in column 1 with 'file: ', 'note: ' or 'replace: ' (a note is one line)");;
    esac
  done
  (( i >= 0 || ${#errors[@]} )) || die "no notes on stdin (lines: file: <path>, note: <text>)"

  local k hashes=() rels=() files=() seen=" " text reason
  for (( k = 0; k <= i; k++ )); do
    hashes[k]=""; rels[k]=""; text="${texts[k]}"; reason="${reasons[k]}"
    # before any message that repeats the path: it must not reach the terminal raw
    if has_ctl "${paths[k]}"; then errors+=("line ${starts[k]}: control characters in the path"); continue; fi
    if [[ -z "$text" ]]; then errors+=("${paths[k]}: no note: line (file: on line ${starts[k]})")
    elif note_clean "${text#=}"; then texts[k]="$CLEAN"
    else errors+=("${paths[k]}: the note $ERR"); fi
    if [[ -z "$reason" ]]; then reasons[k]="-"
    elif note_clean "${reason#=}"; then reasons[k]="$CLEAN"
    else errors+=("${paths[k]}: the replace: reason $ERR"); fi
    if ! map_resolve "${paths[k]}"; then errors+=("$ERR"); continue; fi
    rels[k]="$FREL"; files[k]="$FTOP/$FREL"; hashes[k]="$(file_hash)"
    [[ "$seen" != *" ${hashes[k]} "* ]] || errors+=("${paths[k]}: the same contents twice in one call (one note per version)")
    seen+="${hashes[k]} "
  done

  map_format
  [[ -z "$MAP_BAD" ]] || die "nothing was written: $MAP_BAD"
  # first, so that the lock and the temp file never show in git
  mkdir -p "$MAP_MAIN/.git/info"
  exclude_crew "$MAP_MAIN"
  mkdir -p "$MAP_DIR" || die "cannot create $MAP_DIR"
  [[ -w "$MAP_DIR" ]] || die "cannot write to $MAP_DIR"
  map_lock
  map_format
  [[ -z "$MAP_BAD" ]] || die "nothing was written: $MAP_BAD"
  local cur
  for (( k = 0; k <= i; k++ )); do
    [[ -n "${hashes[k]}" ]] || continue
    cur="$(H_NOW="${hashes[k]}" awk "$MAP_AWK"' FNR > 1 && row() && H "" == ENVIRON["H_NOW"] { c = M ": " T } END { print c }' <(map_notes))"
    if [[ -n "$cur" && "${reasons[k]}" == - ]]; then
      errors+=("${paths[k]}: already noted by $cur (drop this block, or to correct it add a line: replace: <why>)")
    elif [[ -z "$cur" && "${reasons[k]}" != - ]]; then
      errors+=("${paths[k]}: replace: but it has no current note (drop the replace: line)")
    fi
  done
  if (( ${#errors[@]} )); then
    { echo "strawhats: nothing was written:"; printf '  %s\n' "${errors[@]}"; } >&2
    exit 1
  fi

  rm -f "$MAP_TMP"      # a leftover link would be written through
  if [[ -f "$NOTES" ]]; then
    cp "$NOTES" "$MAP_TMP"
    [[ -z "$(tail -c 1 "$MAP_TMP")" ]] || echo >> "$MAP_TMP"
  else
    echo "strawhats-map $MAP_FORMAT" > "$MAP_TMP"
  fi
  local now; now="$(date +%s)"
  for (( k = 0; k <= i; k++ )); do
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "${hashes[k]}" "$who" "${rels[k]}" "${texts[k]}" "${reasons[k]}" >> "$MAP_TMP"
  done
  mv -f "$MAP_TMP" "$NOTES"
  for (( k = 0; k <= i; k++ )); do echo "noted: ${files[k]}"; done
}

cmd_map() {
  export LC_ALL=C          # sizes are bytes, and awk must not reinterpret file names
  # Note text must never reach a child's environment (one string over 128 KB and no program starts). A name the
  # caller exported stays exported when assigned here, local or not, so un-export every name this file assigns
  set +a
  export -n MAP_FORMAT MAP_LIMIT FIND_LIMIT CALLS_USAGE MAP_DEFS name all targets raw kept unread skipped held notread rows godef isfile grep callers callees skips dynfiles dyn big oversize dynfail top CTL C1 MAP_LIB MAP_AWK MAP_COMMON MAP_MAIN MAP_DIR NOTES TOP blobs missing wait shebang re unsearched \
    MAP_BAD MAP_SNAP FTOP FREL ERR CLEAN MAP_TMP MAP_LOCK abs base bytes common cur date dir epoch errors files \
    first found from hashes hit i ignored k line lines list lock n names notes now out p path paths piece \
    rc reason reasons rels scan seen starts state stop t tracked text texts w what who word d
  unset CDPATH TMOUT
  map_ctx
  case "${1-}" in
    find) (( $# == 2 )) || die "usage: strawhats map find <word>"; map_find "$2";;
    note) (( $# == 2 )) || die "usage: strawhats map note <member>  (notes on stdin)"; map_note "$2";;
    calls) (( $# == 2 )) || die "$CALLS_USAGE"; map_calls "$2";;
    *)    if (( $# == 0 )); then map_index
          else (( $# == 1 )) || die "usage: strawhats map [<file> | find <word> | calls <function> | note <member>]"; map_file "$1"; fi;;
  esac
}
