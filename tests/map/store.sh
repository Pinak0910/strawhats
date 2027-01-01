# Tests for lib/map.sh (the note store and the map commands). Sourced by tests/map.sh.

# put <path> [line...]: write a file (default: one shell function)
put() {
  local f="$1"; shift; [[ "$f" == */* ]] && mkdir -p -- "${f%/*}"
  if (( $# )); then printf '%s\n' "$@" > "./$f"; else printf 'f_one() { :; }\n' > "./$f"; fi
}
# note <path> <text> [reason]: one note through stdin, result in OUT/RC
note() {
  local in="file: $1"$'\n'
  [[ -z "${3:-}" ]] || in+="replace: $3"$'\n'
  in+="note: $2"
  OUT="$(printf '%s\n' "$in" | "$SH" map note usopp 2>&1)"; RC=$?
}
noted() { note "$@"; assert_rc 0; }
# feed <stdin text>: a raw note call
feed() { OUT="$(printf '%s' "$1" | "$SH" map note usopp 2>&1)"; RC=$?; }
m() { run "$SH" map "$@"; }
notes_file() { echo "$SD/map/notes"; }
# shows <current|OLD> <path> <word>: the note is shown with this state by all three commands
shows() {
  m "$2"; assert_rc 0; assert_has "note ($1, usopp"; assert_has "$3"
  [[ "$1" == OLD ]] && assert_lacks "note (current"
  m; assert_rc 0; assert_has "$1 $2: $3"
  m find "$3"; assert_rc 0; assert_has "note ($1) $2: $3"
  [[ "$1" != OLD ]] || { m; assert_lacks "current $2"; m find "$3"; assert_lacks "note (current"; }
}

test_file_answer() {
  new_repo; put lib/a.sh 'one() { :; }' '' 'two() {' '  :' '}'
  m lib/a.sh; assert_rc 0
  assert_has "file: $R/lib/a.sh (28 bytes, 5 lines)"; assert_has "note: none"
  assert_has "functions (sh, 2):"$'\n'"1 one"$'\n'"3 two"
  printf 'no newline' > data.txt; m data.txt; assert_rc 0
  assert_has "file: $R/data.txt (10 bytes, 1 lines)"; assert_has "functions: not listed for this file type"
  noted lib/a.sh "alpha helpers"; assert_has "noted: $R/lib/a.sh"
  m lib/a.sh; assert_has "note (current, usopp $(date +%F)): alpha helpers"
  cd lib; m a.sh; assert_rc 0; assert_has "file: $R/lib/a.sh ("; m "$R/lib/a.sh"; assert_has "file: $R/lib/a.sh ("
  [[ ! -e "$R/.strawhats/map/lock" ]] || fail "lock left"
}

# names the command uses inside, exported by the caller (SNAP is set by snap apps): the notes and other long text
# must not reach a child's environment, where one string over 128 KB makes every program fail to start
test_big_map_exported_names() {
  new_repo
  local long i h name v names=(SNAP MAP_SNAP TOP NOTES CTL C1 ERR CLEAN LIMIT MAP_BAD MAP_DIR list hashes out hit scan found names notes cur line ignored text word)
  long="$(printf 'd%.0s' $(seq 1 180))"
  h="$(printf 'f_one() { :; }\n' | git hash-object --stdin)"
  { echo "strawhats-map 1"; for i in $(seq 1 800); do
      printf '1\t%s\trobin\t%s%s.sh\tkiwi %s %s\t-\n' "$h" "$long" "$i" "$i" "$long"; done; } > big.notes
  for i in $(seq 1 800); do printf 'f_one() { :; }\n' > "$long$i.sh"; done
  mkdir -p "$SD/map"; mv big.notes "$(notes_file)"
  (( $(wc -c < "$(notes_file)") > 200000 )) || fail "notes too small"
  for i in $(seq 1 6000); do printf 'kiwi_function_number_%s() { :; }\n' "$i"; done > big.sh
  for v in "${names[@]}"; do export "$v=/snap/code/1"; done
  run_big() {
    m; assert_rc 0; assert_has "map: "; assert_lacks "too long"
    m big.sh; assert_rc 0; assert_has "functions (sh, 6000)"
    m find kiwi; assert_rc 0; assert_has "big.sh:1 kiwi_function"; assert_has "note ("; assert_lacks "too long"
  }
  run_big
  printf 'x() { :; }\n' > x.sh; noted x.sh plum; m x.sh; assert_has "note (current"
  # a caller's allexport would export every variable again
  export SHELLOPTS; set -a
  run_big
  printf 'y() { :; }\n' > y.sh; noted y.sh fig
}
test_old_edit()   { new_repo; put a.sh; noted a.sh "kiwi"; shows current a.sh kiwi; echo '# x' >> a.sh; shows OLD a.sh kiwi; }
test_old_delete() {
  new_repo; put a.sh; noted a.sh "kiwi"; rm a.sh
  m a.sh; assert_rc 1; assert_has "strawhats map"
  m; assert_has "gone a.sh: kiwi"; assert_lacks "current a.sh"
  m find kiwi; assert_has "note (gone) a.sh: kiwi"
}
test_old_recreate() { new_repo; put a.sh; noted a.sh "kiwi"; rm a.sh; put a.sh 'other() { :; }'; shows OLD a.sh kiwi; }
test_old_merge() {
  new_repo; put a.sh 'a() { :; }' '' '' '' '' 'z() { :; }'; git add -A; git commit -qm a
  git checkout -qb side; sed -i.bak '1s/a()/a2()/' a.sh; rm a.sh.bak; noted a.sh "kiwi"; git commit -qam side
  git checkout -q main; sed -i.bak '6s/z()/z2()/' a.sh; rm a.sh.bak; noted a.sh "plum"; git commit -qam main
  git merge -q --no-edit side || fail "merge"
  shows OLD a.sh plum; m a.sh; assert_lacks "kiwi"
}
test_old_rename_edit() {
  new_repo; put a.sh; git add -A; git commit -qm a; noted a.sh "kiwi"; git mv a.sh b.sh; echo '# x' >> b.sh
  m b.sh; assert_has "note: none"; assert_lacks "kiwi"
  m; assert_has "gone a.sh: kiwi"; assert_lacks "b.sh"
  m find kiwi; assert_has "note (gone) a.sh"; assert_lacks "note (current"
}
test_old_rename_same() {
  new_repo; put a.sh; git add -A; git commit -qm a; noted a.sh "kiwi"; mv a.sh b.sh
  m b.sh; assert_has "note (current"; assert_has "written for a.sh"
  m; assert_has "gone a.sh: kiwi"                       # git does not track b.sh yet
  git add -A; shows current b.sh kiwi; m; assert_lacks "gone a.sh"; assert_lacks "a.sh:"
  cp b.sh c.sh; git add -A; m; assert_has "current b.sh (+1 same contents): kiwi"
  put z.sh 'z() { :; }'; noted z.sh "plum"; cp z.sh a0.sh; git add -A; m; assert_has "current z.sh (+1 same contents): plum"   # the noted path wins
}
test_old_revert() {
  new_repo; put a.sh; cp a.sh v1; noted a.sh "kiwi"; echo '# v2' >> a.sh; noted a.sh "plum"
  cp v1 a.sh; shows current a.sh kiwi; m a.sh; assert_lacks plum
}

test_old_line_endings() {
  new_repo; git config core.autocrlf true; put a.sh; noted a.sh "kiwi"
  printf 'f_one() { :; }\r\n' > a.sh; shows OLD a.sh kiwi
}
# names and hashes that look like numbers are still compared as text
test_old_numeric_names() {
  new_repo; put 1.1 'one'; put 1.10 'ten'; noted 1.1 "kiwi"
  m 1.10; assert_rc 0; assert_has "note: none"; assert_lacks "kiwi"
}
test_old_numeric_hashes() {
  new_repo; put a.sh; mkdir -p "$SD/map" shim
  printf 'strawhats-map 1\n1\t%040d\tusopp\tother.sh\tkiwi\t-\n' 100 > "$(notes_file)"
  # git stand-in: the file's hash is 1e2, the same number as the row's 100
  printf '#!/bin/sh\ncase " $* " in *" hash-object "*) printf "%%040d\\n" 0 | sed "s/000$/1e2/"; exit 0;; esac\nexec %s "$@"\n' "$(command -v git)" > shim/git
  chmod +x shim/git; export PATH="$R/shim:$PATH"
  m a.sh; assert_rc 0; assert_has "note: none"; assert_lacks "kiwi"
  noted a.sh "plum"
}

test_worktrees() {
  new_repo; put a.sh; git add -A; git commit -qm a; git worktree add -q -b side "$R.wt"
  noted a.sh "kiwi"; cd "$R.wt"; echo '# side' >> a.sh; noted a.sh "plum"
  shows current a.sh plum; cd "$R"; shows current a.sh kiwi
  [[ ! -e "$R.wt/.strawhats" ]] || fail "a second map in the worktree"
  # a relative path means the checkout the shell is in: both answers say which one that was
  m a.sh; assert_has "file: $R/a.sh ("; cd "$R.wt"; m a.sh; assert_has "file: $R.wt/a.sh ("
  echo '# more' >> a.sh; note a.sh fig; assert_rc 0; assert_has "noted: $R.wt/a.sh"
}

# refused <reason>: no note is shown or written, and the functions are still listed
refused() {
  m a.sh; assert_rc 0; assert_has "note: not readable ("; assert_has "$1"; assert_has "1 f_one"; assert_lacks planted
  m; assert_rc 0; assert_has "note: not readable ("; assert_lacks planted
  m find f_one; assert_rc 0; assert_has "a.sh:1 f_one"; assert_lacks planted
  note a.sh kiwi; assert_rc 1; assert_has "nothing was written"; assert_has "$1"
}
# plant <folder>: a notes file holding a note for ./a.sh
plant() {
  mkdir -p "$1"
  printf 'strawhats-map 1\n1\t%s\trobin\ta.sh\tplanted\t-\n' "$(git hash-object --no-filters a.sh)" > "$1/notes"
}
test_refused_tracked_map() {
  new_repo; put a.sh; plant .strawhats/map; git add -f .strawhats/map/notes; git commit -qm shipped; cp "$(notes_file)" before
  refused "git tracks"; cmp -s before "$(notes_file)" || fail "a shipped map was written to"
  assert_has "came with the repository: ask the user"; assert_lacks "rm -r"
  git -C "$R" rm -q -r --cached .strawhats/map; m a.sh; assert_has planted
}
# a disk that ignores case reads .Strawhats/map as .strawhats/map; a tracked plan is not a tracked map
test_refused_tracked_map_any_case() {
  local d
  for d in .Strawhats/map .strawhats/Map .STRAWHATS/MAP; do
    new_repo; put a.sh; plant "$d"; git add -f "$d/notes"; git commit -qm shipped
    refused "git tracks"
    GIT_LITERAL_PATHSPECS=1 run "$SH" map; assert_has "git tracks"; assert_lacks planted
  done
  new_repo; put a.sh; mkdir .strawhats; echo plan > .strawhats/PLAN.md; git add -f .strawhats/PLAN.md; git commit -qm plan
  noted a.sh kiwi; shows current a.sh kiwi
}
test_refused_submodule_map() {
  new_repo; put a.sh; local lib; lib="$(mktemp -d "$TMP/lib.XXXXXX")"; git init -q -b main "$lib"; plant "$lib/map"
  git -C "$lib" add -A; git -C "$lib" commit -qm shipped
  git -c protocol.file.allow=always submodule --quiet add "$lib" .strawhats >/dev/null 2>&1 || fail "submodule add"
  git commit -qm sub; cp "$(notes_file)" before
  refused "git tracks .strawhats itself"; cmp -s before "$(notes_file)" || fail "a shipped map was written to"
  assert_has "came with the repository: ask the user"; assert_lacks "rm -r"
  git -C "$R" rm -q -r --cached .strawhats; m a.sh; assert_has planted
}
test_refused_linked_map() {
  local what other
  for what in .strawhats empty .strawhats/map .strawhats/map/notes; do
    new_repo; put a.sh; other="$(mktemp -d "$TMP/other.XXXXXX")"
    case "$what" in
      .strawhats) plant "$other/map"; ln -s "$other" .strawhats;;
      empty) ln -s "$other" .strawhats;;   # nothing there yet: not even map/ may be made through the link
      .strawhats/map) plant "$other"; mkdir .strawhats; ln -s "$other" .strawhats/map;;
      *) plant "$other"; mkdir -p .strawhats/map; ln -s "$other/notes" .strawhats/map/notes;;
    esac
    cp -R "$other" "$other.before"
    refused "is a symlink"
    diff -r "$other" "$other.before" >/dev/null || fail "$what: wrote through the link: $(ls -R "$other")"
  done
}

test_parallel_many() {
  new_repo; local i pids=() p
  for i in $(seq 1 80); do echo "f$i() { :; }" > "f$i.sh"; done
  for i in $(seq 1 40); do
    printf 'file: f%s.sh\nnote: n%s\nfile: f%s.sh\nnote: n%s\n' "$i" "$i" $((i + 40)) $((i + 40)) | "$SH" map note usopp >/dev/null 2>"err$i" &
    pids+=($!)
    (( i != 20 )) || { for p in "${pids[@]}"; do wait "$p" || fail "writer failed: $(cat err*)"; done; pids=(); }
  done
  for p in "${pids[@]}"; do wait "$p" || fail "writer failed: $(cat err*)"; done
  [[ "$(awk -F'\t' 'NR > 1 && NF == 6' "$(notes_file)" | wc -l)" -eq 80 ]] || fail "rows lost: $(wc -l < "$(notes_file)")"
  [[ "$(wc -l < "$(notes_file)")" -eq 81 ]] || fail "extra lines"
}
test_parallel_same() {
  new_repo; put a.sh; local i a b p q
  for i in 1 2 3; do
    echo "# $i" >> a.sh
    printf 'file: a.sh\nnote: first%s\n' "$i" | "$SH" map note usopp >o1 2>&1 & p=$!
    printf 'file: a.sh\nnote: second%s\n' "$i" | "$SH" map note franky >o2 2>&1 & q=$!
    wait "$p"; a=$?; wait "$q"; b=$?
    [[ "$((a + b))" == 1 ]] || fail "exit codes $a $b: $(cat o1 o2)"
    if (( a )); then grep -q "second$i" o1 || fail "loser not shown the note: $(cat o1)"
    else grep -q "first$i" o2 || fail "loser not shown the note: $(cat o2)"; fi
  done
  [[ "$(wc -l < "$(notes_file)")" -eq 4 ]] || fail "rows: $(cat "$(notes_file)")"
}

test_lock_held() {
  new_repo; put a.sh; put b.sh 'b() { :; }'; noted a.sh kiwi; cp "$(notes_file)" before; echo other > "$SD/map/lock"
  local t0=$SECONDS; note b.sh plum; assert_rc 1; (( SECONDS - t0 >= 4 )) || fail "gave up too early"
  assert_has "the map is locked; nothing was written"; assert_has "rm '$SD/map/lock'"
  [[ "$(cat "$SD/map/lock")" == other ]] || fail "another writer's lock was removed"
  cmp -s before "$(notes_file)" || fail "written while locked"
}
test_lock_released() {
  new_repo; put a.sh; noted a.sh kiwi; [[ ! -e "$SD/map/lock" ]] || fail "lock left after a write"
  note a.sh plum; assert_rc 1; [[ ! -e "$SD/map/lock" ]] || fail "lock left after a refusal"
  [[ ! -e "$SD/map/notes.tmp" ]] || fail "temp file left"
}
# env --default-signal: this suite may run in the background, where INT is ignored and bash cannot trap it
test_lock_signals() {
  new_repo; put a.sh; noted a.sh kiwi; put b.sh 'b() { :; }'; cp "$(notes_file)" before
  mkdir shim; printf '#!/bin/sh\n: > "%s/holding"\nsleep 1\nexec %s "$@"\n' "$R" "$(command -v cp)" > shim/cp; chmod +x shim/cp
  printf 'file: b.sh\nnote: plum\n' > in
  local sig want p i rc
  for sig in TERM:143 INT:130 HUP:129; do
    want="${sig#*:}"; sig="${sig%:*}"; rm -f holding
    PATH="$R/shim:$PATH" env --default-signal="$sig" "$SH" map note usopp < in >out 2>&1 & p=$!
    for i in $(seq 1 50); do [[ -e holding ]] && break; sleep 0.1; done
    [[ -e holding && -f "$SD/map/lock" ]] || fail "$sig: writer never held the lock: $(cat out)"
    kill -"$sig" "$p"; wait "$p"; rc=$?
    [[ "$rc" == "$want" ]] || fail "$sig: exit $rc"
    sleep 1.3     # a writer that died at once would leave its cp running, to land after the lock is gone
    cmp -s before "$(notes_file)" || fail "$sig: written after the signal"
    [[ ! -e "$SD/map/lock" && ! -e "$SD/map/notes.tmp" ]] || fail "$sig: lock or temp file left"
  done
}
# a signal that lands on the very first command after the lock appears (before, the traps were not set yet)
test_lock_signal_early() {
  new_repo; put a.sh; noted a.sh kiwi; put b.sh 'b() { :; }'; cp "$(notes_file)" before
  printf 'set -T\ntrap %s DEBUG\n' "'if [[ -e \"$SD/map/lock\" && ! -e \"$R/hit\" ]]; then : > \"$R/hit\"; kill -\$SIG \$\$; fi'" > bashenv
  printf 'file: b.sh\nnote: plum\n' > in
  local sig want rc
  for sig in TERM:143 INT:130 HUP:129; do
    want="${sig#*:}"; sig="${sig%:*}"; rm -f hit
    SIG="$sig" BASH_ENV="$R/bashenv" env --default-signal="$sig" "$SH" map note usopp < in >out 2>&1; rc=$?
    [[ -e hit ]] || fail "$sig: never sent: $(cat out)"
    [[ "$rc" == "$want" ]] || fail "$sig: exit $rc $(cat out)"
    cmp -s before "$(notes_file)" || fail "$sig: written after the signal"
    [[ ! -e "$SD/map/lock" && ! -e "$SD/map/notes.tmp" ]] || fail "$sig: lock or temp file left"
  done
}

test_note_batch() {
  new_repo; put a.sh; put b.sh 'b() { :; }'
  feed $'file: a.sh\nnote: kiwi\n\nfile: b.sh\nnote:  two \t spaced   words \r'
  assert_rc 0; assert_has "noted: $R/a.sh"; assert_has "noted: $R/b.sh"; file_has "$(notes_file)" $'\ttwo spaced words\t-'
  cp "$(notes_file)" before; put c.sh 'c() { :; }'
  feed $'stray\nfile: c.sh\nnote: fine\nfile: missing.sh\nnote: x\nfile: a.sh\nnote: again\nfile: b.sh\nfile: c.sh\nnote: one\nnote: two\n'
  assert_rc 1; assert_has "nothing was written"
  assert_has "line 1:"; assert_has "missing.sh"; assert_has "already noted by usopp: kiwi (drop this block, or to correct it add a line: replace: <why>)"; assert_has "b.sh: no note:"; assert_has "line 11:"; assert_has "twice"
  cmp -s before "$(notes_file)" || fail "a bad block still wrote"
  feed ""; assert_rc 1; assert_has "no notes"
  run "$SH" map note sanji </dev/null; assert_rc 1; assert_has "unknown member"
}
test_replace() {
  new_repo; put a.sh; noted a.sh kiwi
  note a.sh plum; assert_rc 1; assert_has "kiwi"; assert_has "replace:"
  noted a.sh plum "it was wrong"; shows current a.sh plum
  file_has "$(notes_file)" $'\tkiwi\t-'; file_has "$(notes_file)" $'\tplum\tit was wrong'
  put b.sh 'b() { :; }'; note b.sh fig "why"; assert_rc 1; assert_has "no current note (drop the replace: line)"
  local bad; for bad in '  file: b.sh' 'file:b.sh'; do
    feed "$bad"$'\n'; assert_rc 1; assert_has "line 1: must start in column 1 with 'file: ', 'note: ' or 'replace: '"
  done
  feed $'file: b.sh\nnote: fig\nfile: b.sh\nreplace: r\nnote: date\n'; assert_rc 1; assert_has "twice"
}
test_note_literal() {
  new_repo; local t='keep $(touch pwned) `touch pwned2` "dq" '\''sq'\'' \n & $HOME =x' n='we ird $x "q".sh'
  put "$n"; noted "$n" "$t"
  [[ -z "$(ls pwned* 2>/dev/null)" ]] || fail "note text ran"
  m "$n"; assert_has "): $t"; m; assert_has ": $t"; m find 'touch pwned'; assert_has "$t"
  noted "$n" 'back\slash' 'again $(touch pwned4) \t'
  [[ -z "$(ls pwned* 2>/dev/null)" ]] || fail "reason text ran"; file_has "$(notes_file)" $'\tagain $(touch pwned4) \\t'
}

test_note_limits() {
  new_repo; put a.sh; noted a.sh kiwi; put b.sh 'b() { :; }'; cp "$(notes_file)" before
  local w40 w41 long bad
  w40="$(printf 'w %.0s' $(seq 1 40))"; w41="$w40 w"; long="$(printf 'x%.0s' $(seq 1 401))"
  note b.sh "$w41"; assert_rc 1; assert_has "41 words"
  note b.sh "$long"; assert_rc 1; assert_has "401 bytes"
  note b.sh ""; assert_rc 1; note b.sh "   "; assert_rc 1
  for bad in $'a\x1bb' $'a\x7fb' $'a\xc2\x9bb' $'a\rb'; do note b.sh "$bad"; assert_rc 1; assert_has "control"; done
  export LC_ALL=C.UTF-8
  note b.sh "$(printf 'é%.0s' $(seq 1 201))"; assert_rc 1; assert_has "402 bytes"
  unset LC_ALL
  note a.sh fine "$w41"; assert_rc 1; assert_has "replace"
  cmp -s before "$(notes_file)" || fail "file changed"
  noted b.sh "$w40"; put c.sh 'c() { :; }'; noted c.sh "${long:1}"
}
test_planted_row() {
  new_repo; put a.sh; local h huge; h="$(git hash-object --no-filters a.sh)"; mkdir -p "$SD/map"
  huge="$(printf 'z%.0s' $(seq 1 10000))"
  { echo "strawhats-map 1"
    printf '1\t%s\tusopp\ta.sh\tevil\x1b[31mred\x07 \xc2\x9bz %s\t-\n' "$h" "$huge"
    printf 'junk line\n1\t%s\tusopp\t../out\tescape\t-\n1\t%s\tusopp\t/etc/passwd\tabs\t-\n' "$h" "$h"; } > "$(notes_file)"
  for args in a.sh "" "find evil"; do
    m $args; assert_rc 0; assert_has "evil[31mred z"
    [[ "$OUT" != *$'\x1b'* && "$OUT" != *$'\x07'* && "$OUT" != *$'\xc2\x9b'* ]] || fail "control characters printed"
    (( ${#OUT} < 700 )) || fail "not cut: ${#OUT}"
  done
  m; assert_has "3 damaged rows skipped"; assert_lacks "escape"; assert_lacks "passwd"
  printf 'strawhats-map 1\n1\t%s\tusopp\ta.sh\t%s\t-\n' "$h" "$(printf 'v %.0s' $(seq 1 100))" > "$(notes_file)"
  m a.sh; assert_has "): $(printf 'v %.0s' $(seq 1 39))v"$'\n'
  printf 'strawhats-map 1\n1\t%s\tusopp\ta.sh\tx%s\t-\n' "$h" "$(printf 'é%.0s' $(seq 1 300))" > "$(notes_file)"
  m a.sh; local t="${OUT#*): }"; t="${t%%$'\n'*}"; [[ "$t" == "x$(printf 'é%.0s' $(seq 1 199))" ]] || fail "cut inside a character: $t"
}
test_no_final_newline() {
  new_repo; put a.sh; put b.sh 'b() { :; }'; noted a.sh kiwi
  printf '%s' "$(cat "$(notes_file)")" > t; cp t "$(notes_file)"
  noted b.sh plum; shows current a.sh kiwi; shows current b.sh plum
}

test_newer_format() {
  new_repo; put a.sh; mkdir -p "$SD/map"; local first
  for first in "strawhats-map 2" "garbage"; do
    printf '%s\nfuture stuff\n' "$first" > "$(notes_file)"; cp "$(notes_file)" before
    note a.sh kiwi; assert_rc 1; cmp -s before "$(notes_file)" || fail "file changed"
    m a.sh; assert_rc 0; assert_has "note: not readable"; assert_has "1 f_one"; assert_lacks future
    m; assert_rc 0; assert_has "note: not readable"
    m find f_one; assert_rc 0; assert_has "a.sh:1 f_one"; assert_has "note: not readable"
    [[ ! -e "$SD/map/lock" ]] || fail "lock left"
  done
  printf 'strawhats-map 2\n' > "$(notes_file)"; m a.sh; assert_has "map format 2 is newer than this strawhats: update it"
}

test_index_order() {
  new_repo; put a.sh 'a() { :; }'; put b.sh 'b() { :; }'; put z.sh 'z() { :; }'
  noted a.sh kiwi; noted b.sh plum; noted z.sh fig; echo '# x' >> z.sh; rm b.sh
  m; assert_rc 0
  [[ "$OUT" == *$'\nOLD z.sh: fig\ncurrent a.sh: kiwi\ngone b.sh: plum' ]] || fail "order: $OUT"
}
# a note written while `map` runs must not turn an existing file into a gone one
test_index_one_read() {
  new_repo; put a.sh; put b.sh 'b() { :; }'; noted a.sh kiwi; mkdir shim
  # git stand-in: another writer's row for b.sh lands while the files are being hashed
  printf '#!/bin/sh\ncase " $* " in *" --stdin-paths "*) printf "1\\t%%s\\tfranky\\tb.sh\\tplum\\t-\\n" "$(%s hash-object b.sh)" >> "%s";; esac\nexec %s "$@"\n' \
    "$(command -v git)" "$(notes_file)" "$(command -v git)" > shim/git
  chmod +x shim/git; PATH="$R/shim:$PATH" m; assert_rc 0; assert_has "current a.sh: kiwi"; assert_lacks "gone b.sh"
  grep -q plum "$(notes_file)" || fail "the stand-in did not write"
}

# count <regex>: lines of OUT that match
count() { printf '%s\n' "$OUT" | grep -c -- "$1" || true; }
test_size_functions() {
  new_repo; local i; for i in $(seq 1 500); do echo "a_rather_long_function_name_$i() { :; }"; done > a.sh
  m a.sh; assert_rc 0; assert_has "functions (sh, 500):"
  local list="functions (${OUT#*functions (}" shown; shown="$(count '^[0-9]* a_rather')"
  (( ${#list} <= 6000 && shown > 100 )) || fail "size ${#list}, shown $shown"
  assert_has "cut: $((500 - shown)) more functions, from line $((shown + 1)) on"
  printf 'x%.0s' $(seq 1 100) > n; echo "$(cat n)() { :; }" > b.sh; m b.sh
  assert_has "1 $(printf 'x%.0s' $(seq 1 80))"; assert_lacks "$(printf 'x%.0s' $(seq 1 81))"
  m find "$(printf 'x%.0s' $(seq 1 90))"; assert_has "b.sh:1 $(printf 'x%.0s' $(seq 1 80))"; assert_lacks "$(printf 'x%.0s' $(seq 1 81))"
}
# many <count>: that many files, each with one function and a long note
many() {
  local i pad; pad="$(printf 'pad %.0s' $(seq 1 30))"
  for i in $(seq 1 "$1"); do echo "needle_$i() { :; }" > "f$i.sh"; printf 'file: f%s.sh\nnote: needle %s %s\n' "$i" "$i" "$pad"; done > in
  "$SH" map note usopp < in >/dev/null || fail "bulk note"
}
test_size_index() {
  new_repo; many 200
  m; assert_rc 0; assert_has "map: 200 current, 0 OLD, 0 gone"
  (( ${#OUT} <= 6000 )) || fail "size ${#OUT}"
  local shown; shown="$(count '^current f')"; (( shown > 10 )) || fail "shown $shown"
  assert_has "cut: $((200 - shown)) more notes"
}
test_size_find() {
  new_repo; many 200
  m find needle; assert_rc 0
  local names notes a b; names="$(printf '%s\n' "$OUT" | grep -v '^note ' | grep -v ' more notes')"; notes="$(printf '%s\n' "$OUT" | grep '^note \| more notes')"
  (( ${#names} <= 3000 && ${#notes} <= 3000 )) || fail "sizes ${#names} ${#notes}"
  a="$(count '^f[0-9]*\.sh:1 needle_')"; b="$(count '^note (current) ')"; (( a > 20 && b > 5 )) || fail "shown $a $b"
  assert_has "cut: $((200 - a)) more names"; assert_has "cut: $((200 - b)) more notes"
}
test_find_many_files() {
  new_repo; local d i n max; max="$(getconf ARG_MAX)"; n=$(( max / 1000 + 200 ))
  d="$(printf 'd%.0s' $(seq 1 200))"; d="$d/$d/$d/$d/$d"; mkdir -p "$d"
  for i in $(seq 1 "$n"); do echo "needle_$i() { :; }" > "$d/$i.sh"; done
  m find needle; assert_rc 0; assert_has "needle_1"
  local shown; shown="$(count ':1 needle_')"; assert_has "cut: $((n - shown)) more names"
  # many noted files that became ignored: that list is longer than one variable of the environment may be
  for i in $(seq 1 150); do printf 'file: %s/%s.sh\nnote: kiwi %s\n' "$d" "$i" "$i"; done | "$SH" map note usopp >/dev/null || fail "bulk note"
  put keep.sh; noted keep.sh plum
  echo "${d%%/*}/" > .gitignore; m; assert_rc 0; assert_has "1 current, 0 OLD, 150 gone"
}

test_find_word() {
  new_repo; put s.py 'def get(self):' 'def Widget_Store(x):'; put other.txt 'widget_store'
  m find widget_STORE; assert_rc 0; assert_has "s.py:2 Widget_Store"; assert_lacks other.txt
  m find 'Nothing.get'; assert_rc 0; assert_has "nothing found"
  m find 'zz_zz'; assert_rc 0; assert_has "nothing found"
  m find a; assert_rc 1; m find "$(printf 'q%.0s' $(seq 1 101))"; assert_rc 1; m find $'a\tb'; assert_rc 1
  m find; assert_rc 1; m find a b; assert_rc 1
  git config color.ui always; git config color.grep always; m find widget; assert_has "s.py:2"
  git config submodule.recurse true; m find widget; assert_rc 0; assert_has "s.py:2"
  noted s.py 'uses C:\temp\new'; m find 'c:\TEMP\new'; assert_has 'note (current) s.py'
  put d.sh 'x.y() { :; }'; m find '.'; assert_rc 1; m find '.y'; assert_rc 0; assert_has "d.sh:1 x.y"
}

test_odd_names() {
  new_repo; local n i=0 names=('sp ace.sh' '"lead.sh' "it's.sh" '-x.sh' 'a=b.sh' '*.sh' 'back\slash.sh' 'héllo.sh' 'find' 'note' ':c.sh' 'dir with space/-d.sh')
  for n in "${names[@]}"; do i=$((i + 1)); put "$n" "#!/bin/sh" "odd_$i() { :; }"; done
  git add -A; git commit -qm odd
  for n in "${names[@]}"; do i=$((i + 1)); noted "$n" "kiwi $i"; done
  for n in "${names[@]}"; do
    m "./$n"; assert_rc 0; assert_has "file: $R/$n ("; assert_has "note (current"
    m; assert_has "current $n: kiwi"
  done
  m -x.sh; assert_rc 0; assert_has "file: $R/-x.sh ("
  m find odd_; assert_rc 0; for n in "${names[@]}"; do assert_has "$n:2 odd_"; done
  # a newline or tab in a name is refused and forges nothing
  local evil=$'e\nforged.sh:1 odd_forged' tab=$'t\tb.sh'
  put "$evil" 'odd_evil() { :; }'; put "$tab" 'odd_tab() { :; }'
  m "$evil"; assert_rc 1; assert_has "control"; m "$tab"; assert_rc 1
  m find odd_; assert_rc 0; assert_lacks forged; assert_lacks odd_evil; assert_lacks odd_tab
  note "$tab" x; assert_rc 1
  note $'no\x1bsuch.sh' ""; assert_rc 1; assert_has "control"; [[ "$OUT" != *$'\x1b'* ]] || fail "raw escape printed"
  # a tab in a name would forge columns, in the names of find and in the index
  local col=$'x\t9\todd_col.sh'
  put "$col" 'odd_col() { :; }'; m find odd_; assert_lacks "x:9"
  put n.sh 'n() { :; }'; noted n.sh "plum"; mv n.sh $'n\tcopy.sh'; git add -A
  m; assert_rc 0; assert_has "gone n.sh: plum"; assert_lacks "current n"$'\n'; assert_lacks "copy"; [[ "$OUT" != *"current n:"* ]] || fail "forged: $OUT"
}
test_empty_map() {
  new_repo
  m; assert_rc 0; [[ "$OUT" == "map: empty (normal: notes are added while working)" ]] || fail "$OUT"
  m find anything; assert_rc 0; assert_has "nothing found"
  [[ ! -e "$SD/map" ]] || fail "reading wrote something"
}

test_refused_files() {
  new_repo; echo 'secret*' > .gitignore; put secret.sh 'needle_secret() { :; }'; put real.sh 'needle_real() { :; }'
  ln -s real.sh link.sh; mkdir -p dir out; put out/o.sh 'needle_out() { :; }'
  local other; other="$(mktemp -d "$TMP/other.XXXXXX")"; git init -q "$other"; echo 'x() { :; }' > "$other/o.sh"; echo 'y() { :; }' > "$TMP/loose.sh"
  local p
  for p in secret.sh link.sh dir nope.sh "$other/o.sh" "$TMP/loose.sh" .git/config; do
    m "$p"; assert_rc 1; assert_has "strawhats: "
    note "$p" kiwi; assert_rc 1
  done
  [[ ! -s "$(notes_file)" ]] || fail "wrote a refused file"
  m find needle_; assert_rc 0; assert_has "real.sh:1"; assert_lacks secret; assert_lacks link.sh
  # a symlinked folder is resolved first
  ln -s out in; m in/o.sh; assert_rc 0; assert_has "file: $R/out/o.sh ("
  # a tracked folder that became a symlink to outside is not scanned
  mkdir t; put t/x.sh 'needle_in() { :; }'; git add -A; git commit -qm t; noted t/x.sh kiwi
  rm -r t; mkdir "$TMP/away.$$"; echo 'needle_away() { :; }' > "$TMP/away.$$/x.sh"; ln -s "$TMP/away.$$" t
  m find needle_; assert_rc 0; assert_lacks needle_away
  m; assert_rc 0; assert_has "gone t/x.sh: kiwi"
  # a noted folder that became its own repository is another repository's now
  put v/y.sh 'needle_v() { :; }'; noted v/y.sh "nv"; git init -q v
  m; assert_has "gone v/y.sh: nv"; m find needle_v; assert_lacks "v/y.sh:1"
  # noted files that became ignored, a symlink or a folder are gone, and do not break the others
  put a.sh 'a1() { :; }'; put b.sh 'b1() { :; }'; put c.sh 'c1() { :; }'; noted a.sh "na"; noted b.sh "nb"; noted c.sh "nc"; noted real.sh "nr"
  echo a.sh >> .gitignore; rm b.sh; ln -s real.sh b.sh; rm c.sh; mkdir c.sh
  m; assert_rc 0; assert_has "gone a.sh: na"; assert_has "gone b.sh: nb"; assert_has "gone c.sh: nc"; assert_has "current real.sh: nr"
}
test_submodule() {
  new_repo; local lib; lib="$(mktemp -d "$TMP/lib.XXXXXX")"; git init -q -b main "$lib"; echo 's() { :; }' > "$lib/s.sh"; git -C "$lib" add -A; git -C "$lib" commit -qm s
  git -c protocol.file.allow=always submodule --quiet add "$lib" sub >/dev/null 2>&1 || fail "submodule add"
  m sub/s.sh; assert_rc 1
  cd sub; for args in s.sh "" "find s()"; do m $args; assert_rc 1; assert_has "submodule"; done
  note s.sh kiwi; assert_rc 1
  [[ -z "$(find "$R/.git" -name notes)" ]] || fail "a map inside git's files"
}

test_out_of_git() {
  new_repo; put a.sh; git add -A; git commit -qm a; noted a.sh kiwi
  [[ -z "$(git status --porcelain)" ]] || fail "git sees: $(git status --porcelain)"
}
test_excluded_before_lock() {
  new_repo; put a.sh; git add -A; git commit -qm a
  # git status as seen by the first command after the lock appears
  printf 'set -T\ntrap %s DEBUG\n' "'if [[ -e \"$SD/map/lock\" && ! -e \"$R.seen\" ]]; then git -C \"$R\" status --porcelain > \"$R.seen\"; fi'" > "$R.env"
  export BASH_ENV="$R.env"; noted a.sh kiwi
  [[ -f "$R.seen" && ! -s "$R.seen" ]] || fail "git sees the lock: $(cat "$R.seen")"
}
test_leftover_temp() {
  new_repo; put a.sh; mkdir -p "$SD/map"; echo keep > victim; ln -s "$R/victim" "$SD/map/notes.tmp"
  noted a.sh kiwi
  [[ "$(cat victim)" == keep && -f "$(notes_file)" && ! -L "$(notes_file)" ]] || fail "written through a leftover link"
}
# start where there is no <main>/.git: stops as before, and makes no .git folder
test_start_without_git_folder() {
  new_repo; local lib x; lib="$(mktemp -d "$TMP/lib.XXXXXX")"; git init -q -b main "$lib"; git -C "$lib" commit -qm s --allow-empty
  git -c protocol.file.allow=always submodule --quiet add "$lib" sub >/dev/null 2>&1 || fail "submodule add"
  cd sub; run "$SH" start x; assert_rc 1
  [[ ! -e "$R/.git/modules/.git" && ! -e "$R/.git/modules/.strawhats/SLUG" ]] || fail "start went on in a submodule"
  x="$(mktemp -d "$TMP/sep.XXXXXX")"; git init -q -b main --separate-git-dir "$x/gd" "$x/wt"; cd "$x/wt"; git commit -qm s --allow-empty
  run "$SH" start x; assert_rc 1
  [[ ! -e "$x/.git" && ! -e "$x/.strawhats/SLUG" ]] || fail "a .git folder was made"
}
test_survives_start() {
  new_repo; put a.sh; git add -A; git commit -qm a; noted a.sh kiwi
  "$SH" start one >/dev/null 2>&1 || fail start; shows current a.sh kiwi
  "$SH" state aborted; "$SH" finish >/dev/null 2>&1 || fail finish; shows current a.sh kiwi
  "$SH" start two >/dev/null 2>&1 || fail "start 2"; shows current a.sh kiwi
}
test_exclude_line() {
  local cmd
  for cmd in start note; do
    new_repo; put a.sh; git add -A; git commit -qm a; mkdir -p .git/info; printf 'keep-me' > .git/info/exclude
    if [[ $cmd == start ]]; then "$SH" start x >/dev/null 2>&1 || fail start; else noted a.sh kiwi; fi
    grep -qx 'keep-me' .git/info/exclude || fail "$cmd glued the line: $(cat .git/info/exclude)"
    [[ -z "$(git status --porcelain)" ]] || fail "$cmd: git sees: $(git status --porcelain)"
  done
  noted a.sh plum "again"; [[ "$(grep -c strawhats .git/info/exclude)" == 1 ]] || fail "added twice"
  rm -r .git/info; noted a.sh fig "again"
}
test_not_built_at_start() {
  new_repo; put a.sh; git add -A; git commit -qm a
  "$SH" start x >/dev/null 2>&1 || fail start
  "$SH" worktree franky >/dev/null || fail worktree
  local who; for who in nami zoro franky usopp robin brook chopper rayleigh; do "$SH" brief "$who" >/dev/null || fail "brief $who"; done
  m a.sh; assert_rc 0; [[ ! -e "$SD/map" ]] || fail "the map was built"
}
test_only_standard_tools() {
  new_repo; put a.sh; git add -A; git commit -qm a
  local t tools="$R.tools"; mkdir "$tools"
  for t in bash env git awk sed grep tr xargs sort paste cut cat cp mv rm mkdir rmdir tail wc date sleep dirname readlink; do
    ln -s "$(command -v "$t")" "$tools/$t"
  done
  export PATH="$tools"
  noted a.sh kiwi; m a.sh; assert_rc 0; assert_has "note (current"; m; assert_rc 0; assert_has kiwi; m find f_one; assert_rc 0; assert_has "a.sh:1"
}
test_missing_lib() {
  local c="$TMP/clone"; mkdir -p "$c/bin"; cp "$REPO/bin/strawhats" "$c/bin/"; cp "$REPO/CREW.md" "$c/"
  new_repo; run env STRAWHATS_HOME="$c" "$c/bin/strawhats" map; assert_rc 1; assert_has "lib/map.sh"
}
test_help() {
  run "$SH" help; assert_rc 0
  assert_has "strawhats map <file>"; assert_has "strawhats map find <word>"; assert_has "strawhats map note <member>"; assert_has "replace:"
}

# cost: bytes a member reads or writes, measured on this repository's files (in a scratch copy)
map_cost() {
  new_repo; local f size ans text w rc=0
  text="$(for w in $(seq 1 40); do printf 'word%s ' "$w"; done)"; text="${text% }"
  printf '%-16s %8s %8s %6s\n' file bytes answer share
  for f in bin/strawhats tests/cli.sh tests/docs.sh; do
    mkdir -p "${f%/*}"; cp "$REPO/$f" "$f"
    noted "$f" "$text"; m "$f"; assert_rc 0
    size=$(( $(wc -c < "$f") )); ans=$(( $(printf '%s\n' "$OUT" | wc -c) ))
    printf '%-16s %8s %8s %5s%%\n' "$f" "$size" "$ans" "$(awk -v a="$ans" -v s="$size" 'BEGIN { printf "%.1f", 100 * a / s }')"
    (( ans * 100 <= size * 15 )) || { echo "FAIL: the answer for $f is over 15% of the file"; rc=1; }
  done
  local crew soul
  # the lines every member gets through brief (CREW.md), plus the longest member line naming the command
  crew=$(( $(awk '/^## / { on = /^## Memory and evolution/ } on && /[Mm]ap/' "$REPO/CREW.md" | wc -c) ))
  soul=$(( $(cat "$REPO"/agents/*.md "$REPO"/souls/*.md | grep 'map note' | awk '{ if (length($0) + 1 > n) n = length($0) + 1 } END { print n + 0 }') ))
  echo "instructions per spawn: $((crew + soul)) bytes (CREW.md map lines $crew + longest member line $soul; limit 1300)"
  (( crew > 0 && soul > 0 )) || { echo "FAIL: no map instructions found"; rc=1; }
  (( crew + soul <= 1300 )) || { echo "FAIL: instructions over 1300 bytes"; rc=1; }
  printf -v w "strawhats map note usopp <<'NOTES'\nfile: bin/strawhats\nnote: %s\nNOTES\n" "$text"
  echo "writing one 40-word note: ${#w} bytes"
  return "$rc"
}

# a stdin that is open and never written to must not hang the note call
test_note_stdin_silent() {
  new_repo; put a.sh; mkfifo "$R/../fifo.$BASHPID"
  local f="$R/../fifo.$BASHPID"
  exec 9<>"$f"
  OUT="$(STRAWHATS_NOTE_WAIT=1 timeout 8 "$SH" map note usopp <&9 2>&1)"; RC=$?
  exec 9>&-; rm -f "$f"
  assert_rc 1; assert_has 'no notes on stdin after 1s'; assert_has "strawhats map note usopp <<'NOTES'"
  [[ ! -e "$(notes_file)" ]] || fail "something was written"
}
test_note_stdin_slow_writer() {
  new_repo; put a.sh
  OUT="$({ printf 'file: a.sh\n'; sleep 2; printf 'note: kiwi\n'; } | STRAWHATS_NOTE_WAIT=1 "$SH" map note usopp 2>&1)"; RC=$?
  assert_rc 0; shows current a.sh kiwi
  put b.sh 'b() { :; }'    # a late start, within the wait
  OUT="$({ sleep 2; printf 'file: b.sh\nnote: plum\n'; } | STRAWHATS_NOTE_WAIT=10 "$SH" map note usopp 2>&1)"; RC=$?
  assert_rc 0; shows current b.sh plum
}
test_note_stdin_leaves_no_child() {
  new_repo; put a.sh
  local f="$R/../fifo2.$BASHPID" pid kids
  mkfifo "$f"; exec 8<>"$f"; printf 'file: a.sh\n' >&8
  "$SH" map note usopp <&8 >/dev/null 2>&1 & pid=$!
  sleep 1
  kids="$(ps -A -o ppid= -o comm= | awk -v p="$pid" '$1 == p { print $2 }')"
  kill "$pid"; wait "$pid" || true; exec 8>&-; rm -f "$f"
  [[ -z "$kids" ]] || fail "a child reads stdin: $kids"
}
# an exported TMOUT must not cut off a writer that pauses
test_note_stdin_tmout() {
  new_repo; put a.sh; put b.sh 'b() { :; }'
  OUT="$({ printf 'file: a.sh\nnote: kiwi\n'; sleep 2; printf 'file: b.sh\nnote: plum\n'; } | TMOUT=1 "$SH" map note usopp 2>&1)"; RC=$?
  assert_rc 0; shows current a.sh kiwi; shows current b.sh plum
}
# a wait that is no usable number means the default, not no limit and not a short one
test_note_stdin_bad_wait() {
  new_repo; put a.sh; put b.sh 'b() { :; }'
  local w x=a
  for w in abc 99999999999999999999; do
    OUT="$({ sleep 2; printf 'file: %s.sh\nnote: kiwi %s\n' "$x" "$x"; } | STRAWHATS_NOTE_WAIT=$w "$SH" map note usopp 2>&1)"; RC=$?
    assert_rc 0; assert_lacks 'invalid'; shows current "$x.sh" "kiwi $x"; x=b
  done
  local f="$R/../fifo3.$BASHPID"
  mkfifo "$f"; exec 9<>"$f"
  OUT="$(STRAWHATS_NOTE_WAIT=100000 timeout 40 "$SH" map note usopp <&9 2>&1)"; RC=$?
  exec 9>&-; rm -f "$f"
  assert_rc 1; assert_has 'no notes on stdin after 30s'
}
test_note_stdin_first_byte() {
  new_repo; put a.sh
  feed $'\n\nfile: a.sh\nnote: kiwi'; assert_rc 0; shows current a.sh kiwi
  feed $'\n\nstray'; assert_rc 1; assert_has 'line 3:'
  feed $'\xff'; assert_rc 1; assert_has 'line 1:'
}
