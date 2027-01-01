# `strawhats map calls`: the files read, the messages and the printed answer (sourced by tests/map.sh, not run).
# The stub tests run a copy of the CLI whose lib/links.awk is a stub; the *_e2e_* tests run the real one.

# stub_cli: sets STUB to such a copy. Its links.awk prints the rows of $STUB_ROWS, or, when that is unset,
# one maybe caller for every line of a file it was given that holds the name. With DYN set (the second run) it
# prints the rows of $STUB_DYN, or nothing
stub_cli() {
  STUB="$(mktemp -d "$TMP/stub.XXXXXX")"; mkdir -p "$STUB/bin" "$STUB/lib"
  cp "$REPO/bin/strawhats" "$STUB/bin/"; cp "$REPO/lib/map.sh" "$REPO/lib/scan.awk" "$STUB/lib/"
  cat > "$STUB/lib/links.awk" <<'AWK'
BEGIN { OFS = "\t"; if (ENVIRON["DYN"] != "") { f = ENVIRON["STUB_DYN"]; if (f != "") while ((getline l < f) > 0) print l; exit } }
BEGIN { f = ENVIRON["STUB_ROWS"]; if (f != "") { while ((getline l < f) > 0) print l; exit } }
FILENAME == ARGV[1] { next }
index($0, ENVIRON["W"]) { print "caller", "maybe", FILENAME, FNR, "(top level)", $0 }
AWK
}
calls() { run "$STUB/bin/strawhats" map calls "$@"; }
# calls_repo: a repository with one Bash function, and the stub CLI
calls_repo() { new_repo; stub_cli; printf 'greet() {\n  :\n}\n' > a.sh; }
# stub_rows <row...>: rows the stub prints; in each, "|" stands for TAB
stub_rows() { export STUB_ROWS="$TMP/stub.rows.$BASHPID"; printf '%s\n' "$@" | tr '|' '\t' > "$STUB_ROWS"; }
# dyn_rows <row...>: rows the stub's second run prints, written the same way
dyn_rows() { export STUB_DYN="$TMP/stub.dyn.$BASHPID"; printf '%s\n' "$@" | tr '|' '\t' > "$STUB_DYN"; }
same() { [[ "$OUT" == "$1" ]] || fail "wanted < got >"$'\n'"$(diff <(printf '%s\n' "$1") <(printf '%s\n' "$OUT"))"; }

NONE_WARNING='callers: none found. This can miss some: calls by a name built at run time or held in a variable or attribute, a default import under another name, or files not read. Check before you change or delete it.'

test_calls_help() {
  run "$SH" help; assert_rc 0; assert_has 'strawhats map calls <function>'
}
test_calls_usage() {
  calls_repo
  local u='usage: strawhats map calls <function>' a
  calls; assert_rc 1; assert_has "$u"
  calls greet x; assert_rc 1; assert_has "$u"
  for a in "" $'a\tb' "a." "$(printf '%0101d' 0)"; do calls "$a"; assert_rc 1; assert_has "$u"; done
}
test_calls_go() {
  calls_repo
  printf 'package a\nfunc Serve() {}\n' > a.go
  calls b.go; assert_rc 1; assert_has 'map calls does not read Go'
  calls a.sh; assert_rc 1; assert_has 'give a function name, not a file'
  calls Serve; assert_rc 1; assert_has 'Serve is defined only in Go (a.go:2): map calls does not read Go'
  echo 'Serve now' > run.sh
  calls Serve; assert_rc 0
  assert_has 'defined: not found in Bash, Python or JS/TS files (defined in Go: a.go:2)'
  assert_has 'maybe run.sh:1 in (top level): Serve now'
  assert_has 'not read: a.go'
}
test_calls_unknown() {
  calls_repo
  calls nosuch; assert_rc 1
  assert_has 'no function called nosuch'; assert_has '(exact case; try: strawhats map find nosuch)'
  echo 'nosuch --now' > n.md
  calls nosuch; assert_rc 1; assert_has 'not read: n.md'
  rm n.md
  echo 'nosuch --now' > b.sh
  calls nosuch; assert_rc 0
  assert_has 'defined: not found in Bash, Python or JS/TS files'
  assert_has 'callers (0 sure, 1 maybe):'
  assert_has 'maybe b.sh:1 in (top level): nosuch --now'
  assert_lacks 'calls ('
}
test_calls_none_warns() {
  calls_repo; stub_rows
  calls greet; assert_rc 0
  same "calls: greet
defined: a.sh:1 greet
$NONE_WARNING
calls: none found"
}
test_calls_answer() {
  calls_repo; echo 'greet' > notes.txt
  stub_rows 'caller|maybe|./z.sh|9|(top level)|trap greet EXIT' 'caller|sure|./z.sh|10|main|greet' \
    'caller|sure|./z.sh|2|main|greet' 'callee|maybe|./a.sh:1|zed|2 definitions|3' \
    'callee|sure|./a.sh:1|map_format|./lib/map.sh:125|259' \
    'skip|comment|./a.sh|2' 'skip|comment|./z.sh|1' 'skip|variable|./z.sh|2'
  calls greet; assert_rc 0
  same "calls: greet
defined: a.sh:1 greet
callers (2 sure, 1 maybe):
sure z.sh:2 in main
sure z.sh:10 in main
maybe z.sh:9 in (top level): trap greet EXIT
calls (1 sure, 1 maybe):
sure map_format lib/map.sh:125 (line 259)
maybe zed 2 definitions (line 3)
not listed: 3 in whole-line comments, 2 shell variables; not read: notes.txt"
}
test_calls_several_definitions() {
  calls_repo; cp a.sh b.sh
  stub_rows 'callee|sure|./b.sh:1|one|./c.sh:1|2'
  calls greet; assert_rc 0
  assert_has 'defined: a.sh:1 greet'; assert_has 'defined: b.sh:1 greet'
  assert_has 'calls from a.sh:1: none found'
  assert_has $'calls from b.sh:1 (1 sure, 0 maybe):\nsure one c.sh:1 (line 2)'
}
test_calls_names() {
  new_repo; stub_cli
  printf 'function run() {}\nexports.run = () => 1\n' > a.js
  printf 'my.fn() {\n  :\n}\n' > b.sh
  stub_rows
  calls exports.run; assert_rc 0
  assert_has 'defined: a.js:1 run'; assert_has 'defined: a.js:2 exports.run'
  calls my.fn; assert_rc 0; assert_has 'defined: b.sh:1 my.fn'
  calls fn; assert_rc 1; assert_has 'no function called fn'        # Bash names match whole
}
# many_callers <sure> <maybe>: stub rows for that many callers
many_callers() {
  local i r=()
  for (( i = 1; i <= $1; i++ )); do r+=("caller|sure|./z.sh|$i|main|greet"); done
  for (( i = 1; i <= $2; i++ )); do r+=("caller|maybe|./y.sh|$i|main|greet"); done
  stub_rows "${r[@]}"
}
hint() { printf "git grep -nwFa -e '%s' -- :/; git grep -nwFa --untracked -e '%s' -- :/" "$1" "$1"; }
# check_cut <sure> <maybe>: listed plus cut is every caller, sure ones first, within 4,000 bytes
check_cut() {
  local last s m bytes left lsure
  many_callers "$1" "$2"; calls greet; assert_rc 0
  assert_has "callers ($1 sure, $2 maybe):"
  s="$(grep -c '^sure ' <<<"$OUT")"; m="$(grep -c '^maybe ' <<<"$OUT")"
  bytes="$(grep -E '^(sure|maybe) ' <<<"$OUT" | wc -c)"
  (( bytes <= 4000 && bytes > 3900 )) || fail "$bytes bytes of callers"
  last="${OUT##*$'\n'}"; left=$(( $1 + $2 - s - m )); lsure=$(( $1 - s ))
  [[ "$last" == "cut: $left more callers ($lsure sure); see all with: $(hint greet)" ]] \
    || fail "listed $s sure, $m maybe; last line: $last"
  (( m == 0 || lsure == 0 )) || fail "a maybe is listed while a sure is cut"
}
test_calls_limit() {
  calls_repo
  check_cut 0 300
  check_cut 250 50
  check_cut 20 280
}
test_calls_limit_calls() {
  calls_repo
  local i r=()
  for (( i = 1; i <= 100; i++ )); do
    cp a.sh "d$i.sh"; r+=("callee|sure|./a.sh:1|fn$i|./c.sh:$i|$i" "callee|maybe|./d$i.sh:1|x|./c.sh:1|2")
  done
  stub_rows "${r[@]}"
  calls greet; assert_rc 0
  local listed bytes left ndefs more
  (( $(grep '^defined: ' <<<"$OUT" | wc -c) <= 1000 )) || fail "definitions over 1000 bytes"
  ndefs="$(grep -c '^defined: ' <<<"$OUT")"
  bytes="$(grep -E '^(calls from|sure |maybe )' <<<"$OUT" | wc -c)"
  (( bytes <= 2000 )) || fail "$bytes bytes of calls"
  listed="$(grep -cE '^(sure|maybe) ' <<<"$OUT")"; left=$(( 200 - listed )); more=$(( 101 - ndefs ))
  local lsure=$(( 100 - $(grep -c '^sure ' <<<"$OUT") ))
  [[ "${OUT##*$'\n'}" == "cut: $more more definitions, $left more calls ($lsure sure), "*" more calls headings; see all with: $(hint greet)" ]] \
    || [[ "${OUT##*$'\n'}" == "cut: $more more definitions, $left more calls ($lsure sure); see all with: $(hint greet)" ]] \
    || fail "last: ${OUT##*$'\n'}"
}
# AC-8, the files: untracked, marked -diff, holding a NUL, unmerged; links and nested repositories are named
test_calls_files() {
  new_repo; stub_cli
  printf 'greet() {\n  :\n}\n' > a.sh
  printf 'greet\n' > diffed.sh; echo 'diffed.sh -diff' > .gitattributes
  printf 'x="\0"\ngreet\n' > nul.sh
  git add a.sh diffed.sh nul.sh .gitattributes; git commit -q -m files
  git checkout -q -b other; echo 'greet two' >> a.sh; git commit -qam two
  git checkout -q main; echo 'greet one' >> a.sh; git commit -qam one
  git merge -q other >/dev/null 2>&1; [[ -n "$(git ls-files -u)" ]] || fail "no unmerged path"
  printf 'greet\n' > untracked.sh
  calls greet; assert_rc 0
  assert_has 'maybe untracked.sh:1 '; assert_has 'maybe diffed.sh:1 '; assert_has 'maybe nul.sh:2 '
  [[ "$(grep -c '^defined: ' <<<"$OUT")" == 1 ]] || fail "one definition wanted: $OUT"
  [[ "$(grep -c '^maybe untracked.sh:1 ' <<<"$OUT")" == 1 ]] || fail "listed twice: $OUT"
  echo greet > 1.md; echo greet > 2.md; echo greet > 3.md; echo greet > 4.md
  calls greet; assert_rc 0; assert_has 'not read: 1.md, 2.md, 3.md (+1 files)'
}
test_calls_from_subfolder() {
  calls_repo; mkdir sub; echo 'greet' > b.sh; cd sub || exit 1
  calls greet; assert_rc 0; assert_has 'maybe b.sh:1 '
}
test_calls_temp_removed() {
  calls_repo; local t; t="$(mktemp -d "$TMP/t.XXXXXX")"
  TMPDIR="$t" calls greet; assert_rc 0
  TMPDIR="$t" calls nosuch; assert_rc 1
  printf 'BEGIN { exit 3 }\n' > "$STUB/lib/links.awk"
  TMPDIR="$t" calls greet; assert_rc 1; assert_has 'search failed'
  [[ -z "$(ls -A "$t")" ]] || fail "left behind: $(ls -A "$t")"
}

# the printed command, run from a subfolder, must reach every caller: root files and ignored tracked ones
test_calls_cut_hint_runs() {
  calls_repo; mkdir sub
  echo greet > cfg.sh; echo cfg.sh > .gitignore; git add -f cfg.sh
  echo greet > new.sh
  many_callers 0 300; cd sub || exit 1
  calls greet; assert_rc 0
  local found; found="$(eval "${OUT##*see all with: }")"
  [[ "$found" == *cfg.sh:1:* && "$found" == *new.sh:1:* ]] || fail "the hint finds: $found"
}
test_calls_tracked_ignored() {
  calls_repo; echo greet > cfg.sh; echo cfg.sh > .gitignore; git add -f cfg.sh
  calls greet; assert_rc 0; assert_has 'maybe cfg.sh:1 '
}
# fake <program> <pattern>: that program on PATH fails when its arguments match
fake() {
  local d real; d="$(mktemp -d "$TMP/fake.XXXXXX")"; real="$(command -v "$1")"
  printf '#!/bin/sh\ncase "$*" in %s) exit 2;; esac\nexec %s "$@"\n' "$2" "$real" > "$d/$1"
  chmod +x "$d/$1"; FAKE="$d"
}
# a failing step is never an answer
test_calls_search_failures() {
  calls_repo; echo greet > b.sh
  local f
  for f in 'sort|*-k2,2r*' 'sort|*-k6,6n*' 'sort|*-k3,3n*' 'grep|*^caller*' 'grep|*^skip*' 'git|grep*' 'git|grep*--untracked*'; do
    fake "${f%%|*}" "${f#*|}"
    PATH="$FAKE:$PATH" calls greet; assert_rc 1; assert_has 'search failed'; assert_lacks 'callers'
  done
  printf 'BEGIN { exit 3 }\n' > "$STUB/lib/scan.awk"
  calls greet; assert_rc 1; assert_has 'search failed'
}
test_calls_not_searched() {
  calls_repo
  echo greet > u.sh; chmod 0 u.sh
  git init -q nested; echo greet > nested/n.sh
  echo greet > "$TMP/outside.$BASHPID"; ln -s "$TMP/outside.$BASHPID" link.sh
  ln -s a.sh inside.sh
  calls greet; assert_rc 0
  [[ -r u.sh ]] && return 0     # root reads anything
  assert_has 'not read: link.sh, nested, u.sh'; assert_lacks 'inside.sh'
}
test_calls_exact_name() {
  new_repo; stub_cli
  printf 'my.fn() {\n  :\n}\ngreet() {\n  :\n}\n' > a.sh
  echo myxfn > x.md; calls my.fn; assert_rc 0; assert_lacks 'x.md'
  printf 'Greet\ngreeting\n' > g.md; calls greet; assert_rc 0; assert_lacks 'g.md'
  printf 'function run() {}\n' > r.js; printf 'run()\n' > s.js
  calls exports.run; assert_rc 0; assert_has 'maybe s.js:1 '
}
test_calls_file_and_class_names() {
  calls_repo; echo x > greet; printf 'class Foo:\n    pass\n' > f.py
  calls greet; assert_rc 0; assert_has 'defined: a.sh:1 greet'
  calls 'class Foo'; assert_rc 0; assert_has 'defined: f.py:1 class Foo'
  printf 'def sh():\n    pass\n' > s.py
  calls a.sh; assert_rc 1; assert_has 'give a function name, not a file'
}
test_calls_dropped_heading_and_nul() {
  calls_repo; cp a.sh b.sh
  local i r=()
  for (( i = 1; i <= 90; i++ )); do r+=("callee|sure|./a.sh:1|fn$i|./c.sh:$i|$i"); done
  stub_rows "${r[@]}"
  calls greet; assert_rc 0; assert_has '1 more calls headings'
  unset STUB_ROWS; printf 'greet "a\0b"\n' > n.sh
  calls greet; assert_rc 0; assert_lacks 'null byte'
}
test_calls_names_unexported() {
  local n list; list=" $(sed -n '/export -n MAP_FORMAT/,/unset CDPATH/p' "$REPO/lib/map.sh" | tr '\\\n' '  ') "
  for n in $(sed -n '/^map_calls() {/,/^}/s/^  local //p' "$REPO/lib/map.sh" | sed 's/=([^)]*)//g; s/="[^"]*"//g'); do
    [[ "$list" == *" $n "* ]] || fail "$n is not in cmd_map's export -n list"
  done
}

# ---------- unresolved calls (the second run) ----------
UNRESOLVED='not known to call greet; calls through attributes and some other forms are not shown:'
test_calls_unresolved_section() {
  calls_repo; echo greet > b.sh
  stub_rows 'caller|maybe|./b.sh|1|(top level)|greet'
  dyn_rows 'dyn|./z.sh|4|run_it|"$cmd" --now|0'
  calls greet; assert_rc 0
  same "calls: greet
defined: a.sh:1 greet
callers (0 sure, 1 maybe):
maybe b.sh:1 in (top level): greet
unresolved calls (1), $UNRESOLVED
  z.sh:4 in run_it: \"\$cmd\" --now
calls: none found"
  stub_rows
  calls greet; assert_rc 0
  assert_has "$NONE_WARNING See unresolved calls below."
  assert_has "unresolved calls (1), $UNRESOLVED"
}
test_calls_unresolved_none() {
  calls_repo; stub_rows
  calls greet; assert_rc 0
  assert_has 'held in a variable or attribute'
  assert_lacks 'unresolved'
}
# the second run reads every file of a known language except Go, with or without the name; DYN from the caller's
# environment must not turn the first run into the second
test_calls_unresolved_files() {
  calls_repo; echo ':' > other.sh; printf 'x = 1\n' > p.py; printf 'package a\n' > g.go; echo x > n.md
  cat > "$STUB/lib/links.awk" <<'AWK'
BEGIN { OFS = "\t" }
FILENAME == ARGV[1] { next }
FNR == 1 && ENVIRON["DYN"] == "1" && ENVIRON["W"] == "" { print "dyn", FILENAME, 1, "(top level)", "x", 0 }
AWK
  DYN=9 calls greet; assert_rc 0
  assert_has 'unresolved calls (3)'
  assert_has '  other.sh:1 '; assert_has '  p.py:1 '; assert_has '  a.sh:1 '
  assert_lacks 'g.go:'; assert_lacks 'n.md:'
  # a DYN that reached the first run would hide every caller
  calls_repo; echo greet > b.sh
  DYN=9 calls greet; assert_rc 0; assert_has 'maybe b.sh:1 '
}
# files over 1,000,000 bytes are left out of the second run only, and counted, also when there is no section
test_calls_unresolved_size_limit() {
  calls_repo; mkdir 'a b'
  cat > "$STUB/lib/links.awk" <<'AWK'
BEGIN { OFS = "\t" }
FILENAME == ARGV[1] { next }
ENVIRON["DYN"] != "" { if (FNR == 1) print "dyn", FILENAME, 1, "(top level)", "x", 0; next }
index($0, ENVIRON["W"]) { print "caller", "maybe", FILENAME, FNR, "(top level)", $0 }
AWK
  sized() { { echo greet; head -c $(( $2 - 7 )) /dev/zero | tr '\0' '#'; echo; } > "$1"; }
  sized 'a b/under.sh' 1000000; sized ./-over.sh 1000001
  calls greet; assert_rc 0
  local line='not searched for unresolved calls, over 1,000,000 bytes: 1 Bash, Python or JS/TS files'
  assert_has "$line"; assert_has 'unresolved calls (2)'
  assert_has '  a b/under.sh:1 '; assert_lacks '  -over.sh:1 in'
  assert_has 'maybe -over.sh:1 '; assert_has 'maybe a b/under.sh:1 '
  # the count stands when no section does
  rm 'a b/under.sh'; sized a.sh 1000001
  calls greet; assert_rc 0; assert_lacks 'unresolved calls ('
  assert_has 'not searched for unresolved calls, over 1,000,000 bytes: 2 Bash, Python or JS/TS files'
}
# a failed second run is never "no unresolved calls": the callers stay, a line says so and the status is not 0
test_calls_unresolved_failed_run() {
  calls_repo
  cat > "$STUB/lib/links.awk" <<'AWK'
BEGIN { if (ENVIRON["DYN"] != "") exit 3; f = ENVIRON["STUB_ROWS"]; if (f != "") while ((getline l < f) > 0) print l }
AWK
  local failed='unresolved calls could not be read: the search for them failed'
  calls greet; assert_rc 1; assert_has "$NONE_WARNING"; assert_has "$failed"; assert_has 'calls: none found'
  assert_lacks 'See unresolved'; assert_lacks 'unresolved calls ('
  stub_rows 'caller|maybe|./b.sh|1|(top level)|greet'; echo greet > b.sh
  calls greet; assert_rc 1; assert_has 'maybe b.sh:1 '; assert_has "$failed"
  unset STUB_ROWS
  calls_repo; dyn_rows 'dyn|./z.sh|4|f|"$c"|0'
  local f
  for f in 'sort|*-k5,5n*' 'awk|*near*'; do
    fake "${f%%|*}" "${f#*|}"
    PATH="$FAKE:$PATH" calls greet; assert_rc 1; assert_has 'search failed'; assert_lacks 'callers'
  done
}
# caps rows last; then files that hold or define the name, then a defining file's folder and its parents, then the
# rest; then path and line
test_calls_unresolved_order() {
  new_repo; stub_cli; mkdir -p lib/sub other
  printf 'greet() {\n  :\n}\n' > lib/sub/a.sh; echo greet > other/holds.sh; stub_rows
  dyn_rows 'dyn|./aaa/rest.sh|1|f|t|0' 'dyn|./lib/sub/caps.sh|1|f|t|1' 'dyn|./lib/near.sh|10|f|t|0' \
    'dyn|./lib/near.sh|9|f|t|0' 'dyn|./top.sh|1|f|t|0' 'dyn|./other/holds.sh|1|f|t|0' 'dyn|./lib/sub/a.sh|1|f|t|0' \
    'dyn|./lib/subx/rest.sh|1|f|t|0' 'dyn|./other/holds.sh|2|f|t|1'
  calls greet; assert_rc 0
  local got; got="$(sed -n 's/^  \([^ ]*\) in f: t$/\1/p' <<<"$OUT" | tr '\n' ' ')"
  [[ "$got" == "lib/sub/a.sh:1 other/holds.sh:1 lib/near.sh:9 lib/near.sh:10 top.sh:1 aaa/rest.sh:1 lib/subx/rest.sh:1 other/holds.sh:2 lib/sub/caps.sh:1 " ]] \
    || fail "order: $got"
}
test_calls_unresolved_cap() {
  calls_repo; echo greet > z_holds.sh; stub_rows
  local i j r=()
  for (( i = 1; i <= 12; i++ )); do
    for (( j = 1; j <= 8; j++ )); do r+=("dyn|./f$((i + 10)).sh|$j|run_tests|if ( \"\$t\" ) >\"\$TMP/out\" 2>&1; then|0"); done
  done
  r+=('dyn|./a.sh|1|f|"$PROG"|1' 'dyn|./z_holds.sh|5|f|"$c"|0')
  dyn_rows "${r[@]}"
  calls greet; assert_rc 0
  assert_has 'unresolved calls (98), '
  local shown bytes cut left sum
  shown="$(grep -c '^  [^ ]*:[0-9]* in ' <<<"$OUT")"
  bytes="$(grep '^  [^ ]*:[0-9]* in ' <<<"$OUT" | wc -c)"
  (( bytes <= 1000 && bytes > 900 )) || fail "$bytes bytes of rows"
  cut="$(grep '^  cut: ' <<<"$OUT")"
  left="${cut#  cut: }"; left="${left%% *}"
  (( shown + left == 98 )) || fail "$shown shown + $left cut is not 98"
  sum="$(grep -o '([0-9]*)' <<<"$cut" | tr -d '()' | awk '{ s += $1 } END { print s }')"
  (( sum == left )) || fail "the file counts add to $sum, not $left: $cut"
  [[ "$(grep -o '\.sh ([0-9]*)' <<<"$cut" | wc -l)" == 8 && "$cut" == *', +'*' files ('* ]] || fail "cut line: $cut"
  [[ "$(grep -m1 '^  ' <<<"$OUT")" == '  z_holds.sh:5 '* ]] || fail "the holder file is not first"
  assert_lacks '  a.sh:1 in'
}
test_calls_unresolved_cut_long_paths() {
  calls_repo; stub_rows
  local i r=() long; long="$(printf 'd%.0s' {1..600})"
  for (( i = 10; i < 40; i++ )); do r+=("dyn|./$long$i.sh|1|f|\"\$c\"|0"); done
  dyn_rows "${r[@]}"
  calls greet; assert_rc 0
  local bytes; bytes="$(grep '^  cut: ' <<<"$OUT" | wc -c)"
  (( bytes < 900 )) || fail "the cut line has $bytes bytes"
}
# unresolved_e2e <file> <content> <row>: the real links.awk finds the call through a value
unresolved_e2e() {
  grep -q 'ENVIRON\["DYN"\]' "$REPO/lib/links.awk" || fail "lib/links.awk has no DYN mode yet: this test needs the merged file"
  new_repo; printf '%s\n' "$2" > "$1"
  run "$SH" map calls greet; assert_rc 0
  assert_has 'callers: none found.'; assert_has 'See unresolved calls below.'
  assert_has 'unresolved calls (1), '; assert_has "  $1:$3"
}
test_calls_unresolved_e2e_sh() {
  unresolved_e2e a.sh $'greet() {\n  :\n}\nmain() {\n  "$1"\n}' '5 in main: "$1"'
}
test_calls_unresolved_e2e_py() {
  unresolved_e2e a.py $'def greet():\n    pass\ndef main(f):\n    f()' '4 in main: f()'
}
test_calls_unresolved_e2e_js() {
  unresolved_e2e a.js $'function greet() {}\nfunction main(f) {\n  f()\n}' '3 in main: f()'
}

# ---------- with the real lib/links.awk ----------
# e2e <file> <content> <caller line> : one definition "greet" that calls "helper", called once from "main"
e2e() {
  [[ -f "$REPO/lib/links.awk" ]] || fail "lib/links.awk is not merged yet: this test needs the real file"
  new_repo; printf '%s\n' "$2" > "$1"
  run "$SH" map calls greet; assert_rc 0
  assert_has 'callers (1 sure, 0 maybe):'; assert_has "sure $1:$3 in main"; assert_has "sure helper $1:1 "
  run "$SH" map calls helper; assert_rc 0; assert_has 'in greet'
}
test_calls_e2e_sh() {
  e2e a.sh $'helper() {\n  :\n}\ngreet() {\n  helper\n}\nmain() {\n  greet\n}' 8
}
test_calls_e2e_py() {
  e2e a.py $'def helper():\n    pass\ndef greet():\n    helper()\ndef main():\n    greet()' 6
}
test_calls_e2e_js() {
  e2e a.ts $'function helper() {}\nfunction greet() {\n  helper()\n}\nfunction main() {\n  greet()\n}' 6
}
test_calls_sparse_skipped_files_are_named() {
  calls_repo; mkdir core app; mv a.sh core/lib.sh; echo greet > app/use.sh; echo other > app/other.sh
  git add -A; git commit -q -m sparse; git sparse-checkout set core
  [[ ! -e app/use.sh ]] || fail "app/use.sh should be outside the sparse checkout"
  calls greet; assert_rc 0; assert_has 'not read: app/use.sh'; assert_lacks 'app/other.sh'
}
# a partial clone: git grep cannot read a skipped file's missing blob and says so only on stderr
test_calls_sparse_partial_clone() {
  calls_repo; mkdir core app; mv a.sh core/lib.sh; echo greet > app/use.sh; echo other > app/other.sh
  git add -A; git commit -q -m sparse; git config uploadpack.allowFilter true
  local src="$R" dst="$R.partial"
  git clone -q --filter=blob:none --no-checkout "file://$src" "$dst" 2>/dev/null; cd "$dst" || return
  git sparse-checkout set core; git checkout -q main
  [[ -n "$(git rev-list --objects --all --missing=print | grep '^?')" ]] || fail "the clone should lack blobs"
  git cat-file -e HEAD:app/other.sh    # fetched now: a blob that is there and lacks the name is not named
  local oid; oid="$(git rev-parse HEAD:app/use.sh)"
  calls greet; assert_rc 0; assert_has 'not read: app/use.sh'; assert_lacks 'not read: app/other.sh'; assert_lacks ', app/other.sh'
  assert_lacks 'unable to read'
  git rev-list --objects --all --missing=print | grep -qx "?$oid" || fail "the missing blob was fetched"
  # a failing step is never an answer
  local f
  for f in 'git|*ls-files*-t*-s*' 'git|*cat-file*' 'awk|*gone\ *substr*' 'git|*grep*-n*^#!*' 'awk|*sh\[*'; do
    fake "${f%%|*}" "${f#*|}"
    PATH="$FAKE:$PATH" calls greet; assert_rc 1; assert_has 'search failed'; assert_lacks 'callers'
  done
  # when the index search fails, every skipped file is named
  fake git '*grep*-F*--cached*'
  PATH="$FAKE:$PATH" calls greet; assert_rc 0; assert_has 'not read: app/other.sh, app/use.sh'
}
test_calls_sparse_newline_name_no_stray_error() {
  calls_repo; mkdir core app; mv a.sh core/lib.sh; echo greet > app/$'nl\nx.sh'
  git add -A; git commit -q -m sparse; git config uploadpack.allowFilter true
  local dst="$R.partial"
  git clone -q --filter=blob:none --no-checkout "file://$R" "$dst" 2>/dev/null; cd "$dst" || return
  git sparse-checkout set core; git checkout -q main
  calls greet; assert_rc 0; assert_has 'not read: app/nl?x.sh'; assert_lacks 'error:'
}
# the second run reads the disk only, so the files of its languages outside the checkout are counted
test_calls_sparse_unsearched_count() {
  calls_repo; mkdir core app; mv a.sh core/lib.sh
  echo : > app/a.sh; echo pass > app/b.py; echo ';' > app/c.ts; printf '#!/usr/bin/env -S bash -e\n' > app/tool
  printf 'x\n#!/bin/sh\n' > app/doc; echo x > app/n.md; echo 'package a' > app/g.go
  git add -A; git commit -q -m sparse; git sparse-checkout set core
  local want='not searched for unresolved calls, outside the sparse checkout: 4 Bash, Python or JS/TS files'
  stub_rows; calls greet; assert_rc 0; assert_has "$want"; assert_lacks 'unresolved calls ('
  dyn_rows 'dyn|./core/lib.sh|1|f|"$c"|0'
  calls greet; assert_rc 0; assert_has "$want"; assert_has 'unresolved calls (1)'
  git sparse-checkout disable
  calls greet; assert_rc 0; assert_lacks 'outside the sparse checkout'
}
