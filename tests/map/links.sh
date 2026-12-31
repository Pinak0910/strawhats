# lib/links.awk: the callers and callees behind `strawhats map calls` (sourced by tests/map.sh, not run).

links_dir() { cd "$(mktemp -d "$TMP/links.XXXXXX")" || exit 1; }
# links_out <awk> <name> <path...>: scan the paths, leave Go out, run links.awk; rows sorted
links_out() {
  local a="$1" w="$2"; shift 2
  LC_ALL=C awk -f "$REPO/lib/scan.awk" "$@" | awk -F'\t' '$2 == 0 { go[$1] = ($3 == "go") } !go[$1]' > "$TMP/links.defs"
  LC_ALL=C W="$w" $a -f "$REPO/lib/links.awk" "$TMP/links.defs" "$@" 2>"$TMP/links.err" | LC_ALL=C sort
  [[ ${PIPESTATUS[0]} == 0 && ! -s "$TMP/links.err" ]]
}
# links <name> <rows> <path...>: every awk present must give exactly these rows; a row is written with ^ for TAB
links() {
  local w="$1" expect got a; expect="$(printf '%s\n' "$2" | tr '^' '\t' | grep . | LC_ALL=C sort)"; shift 2
  for a in awk mawk gawk "busybox awk"; do
    command -v "${a%% *}" >/dev/null || continue
    got="$(links_out "$a" "$w" "$@")" || fail "$a: $(cat "$TMP/links.err")"
    [[ "$got" == "$expect" ]] || fail "$a: wanted < got >"$'\n'"$(diff <(printf '%s\n' "$expect") <(printf '%s\n' "$got"))"
  done
}

test_links_sh_rows() {
  links_dir
  cat > lib.sh <<'SH'
say() { echo "$*"; }
helper() { :; }
run() {
  helper
  say "hi"
  cat <<EOF
}
EOF
  echo "a 'b"; helper
}
SH
  cat > main.sh <<'SH'
#!/usr/bin/env bash
say start
out="$(say)"
if say; then say; fi
trap 'say' EXIT
# say in a comment
echo $say ${say} say=1
f=$f; say
echo done # say
alias s=say
SH
  links say '
caller^sure^./lib.sh^5^run^say "hi"
caller^sure^./main.sh^2^(top level)^say start
caller^sure^./main.sh^3^(top level)^out="$(say)"
caller^sure^./main.sh^4^(top level)^if say; then say; fi
caller^maybe^./main.sh^5^(top level)^trap '"'"'say'"'"' EXIT
caller^sure^./main.sh^8^(top level)^f=$f; say
caller^maybe^./main.sh^9^(top level)^echo done # say
caller^maybe^./main.sh^10^(top level)^alias s=say
skip^comment^./main.sh^1
skip^variable^./main.sh^1' ./lib.sh ./main.sh
  # callees go on past a column-0 "}" in a heredoc, as maybe
  links run '
callee^sure^./lib.sh:3^helper^./lib.sh:2^4
callee^sure^./lib.sh:3^say^./lib.sh:1^5' ./lib.sh
}

test_links_sh_maybe_rules() {
  links_dir
  cat > a.sh <<'SH'
say() { :; }
case $x in
  say) : ;;
  say|y) : ;;
esac
say-all
say.sh
say:x
say=(1)
say )
arr=(say x)
arr=(
  say
)
echo say
"say"
echo "
say
"
cat <<EOF
say
# $(say)
EOF
echo a \
  say
[[ -n x && say ]]
(( say > 0 ))
awk '
# say
'
x | say; y && say
( say; )
true && \
  say
while say; do ! say; done
x="$(say a)"
echo '$(say)'
SH
  local m='caller^maybe^./a.sh^' s='caller^sure^./a.sh^'
  links say "
${m}3^(top level)^say) : ;;
${m}4^(top level)^say|y) : ;;
${m}6^(top level)^say-all
${m}7^(top level)^say.sh
${m}8^(top level)^say:x
skip^variable^./a.sh^1
${m}10^(top level)^say )
${m}11^(top level)^arr=(say x)
${m}13^(top level)^say
${m}15^(top level)^echo say
${m}16^(top level)^\"say\"
${m}18^(top level)^say
${m}21^(top level)^say
${m}22^(top level)^# \$(say)
${m}25^(top level)^say
${m}26^(top level)^[[ -n x && say ]]
${m}27^(top level)^(( say > 0 ))
${m}29^(top level)^# say
${s}31^(top level)^x | say; y && say
${s}32^(top level)^( say; )
${s}34^(top level)^say
${s}35^(top level)^while say; do ! say; done
${s}36^(top level)^x=\"\$(say a)\"
${m}37^(top level)^echo '\$(say)'" ./a.sh
}

test_links_sh_enclosing() {
  links_dir
  cat > a.sh <<'SH'
t() { :; }
one() { t; }
t
two() {
  cat <<EOF
}
EOF
  t
}
t
sub() (
  t
)
SH
  links t '
caller^sure^./a.sh^2^one^one() { t; }
caller^sure^./a.sh^3^(top level)^t
caller^sure^./a.sh^8^two^t
caller^sure^./a.sh^10^(top level)^t
caller^sure^./a.sh^12^sub^t' ./a.sh
  links two 'callee^sure^./a.sh:4^t^./a.sh:1^8' ./a.sh
  # a "}" at the indent after the closing line: the function may go on that far, so maybe
  printf 't() { :; }\nf() {\n  :\n}\n{\n  t\n}\n' > b.sh
  links f 'callee^maybe^./b.sh:2^t^./b.sh:1^6' ./b.sh
  links one 'callee^sure^./a.sh:2^t^./a.sh:1^2' ./a.sh
}

test_links_recursion_and_same_name() {
  links_dir
  printf 'f() { f; }\n' > a.sh
  printf 'g() { :; }\nh() { g; }\n' > b.sh
  printf 'g() { :; }\n' > c.sh
  links f '
caller^sure^./a.sh^1^f^f() { f; }
callee^sure^./a.sh:1^f^./a.sh:1^1' ./a.sh
  links g 'caller^maybe^./b.sh^2^h^h() { g; }' ./b.sh ./c.sh
  links h 'callee^maybe^./b.sh:2^g^2 definitions^2' ./b.sh ./c.sh
}

test_links_py_rows() {
  links_dir
  mkdir pkg
  cat > pkg/tools.py <<'PY'
def load(path):
    return path

def clean(x):
    return x

def main():
    sql = """
select 1
"""
    clean(load("a"))
PY
  cat > app.py <<'PY'
from pkg.tools import load
from pkg.tools import clean as tidy

class Box:
    def fill(self):
        load("x")
        self.load("y")
        handlers = [load]
        print("call load() now")
        return 1  # load(1)
        # load(2)

def go():
    tidy(3)
    return load(4)
PY
  links load '
caller^sure^./pkg/tools.py^11^main^clean(load("a"))
caller^maybe^./app.py^1^(top level)^from pkg.tools import load
caller^sure^./app.py^6^fill^load("x")
caller^maybe^./app.py^7^fill^self.load("y")
caller^maybe^./app.py^8^fill^handlers = [load]
caller^maybe^./app.py^9^fill^print("call load() now")
caller^maybe^./app.py^10^fill^return 1  # load(1)
caller^sure^./app.py^15^go^return load(4)
skip^comment^./app.py^1' ./pkg/tools.py ./app.py
  links clean '
caller^sure^./pkg/tools.py^11^main^clean(load("a"))
caller^maybe^./app.py^2^(top level)^as tidy: from pkg.tools import clean as tidy
caller^maybe^./app.py^14^go^as tidy: tidy(3)' ./pkg/tools.py ./app.py
  links main '
callee^sure^./pkg/tools.py:7^clean^./pkg/tools.py:4^11
callee^sure^./pkg/tools.py:7^load^./pkg/tools.py:1^11' ./pkg/tools.py ./app.py
  links go '
callee^maybe^./app.py:13^clean^./pkg/tools.py:4^14
callee^sure^./app.py:13^load^./pkg/tools.py:1^15' ./pkg/tools.py ./app.py
}

test_links_py_sure_rules() {
  links_dir
  mkdir other
  printf 'def join(a):\n    pass\nclass K:\n    def meth(self):\n        meth()\n        join(1)\n' > path.py
  # another module of that name, no import, an import over two lines, a re-export
  printf 'from os.path import join\njoin(1)\n' > a.py
  printf 'join(1)\n' > b.py
  printf 'from path import (\n    join,\n)\njoin(1)\n' > c.py
  printf 'from path import join\ndef f(join):\n    join(1)\n' > d.py
  printf 'from path import join\njoin = wrap(join)\njoin(1)\n' > e.py
  printf 'from path import join\n' > other/__init__.py
  links join '
caller^sure^./path.py^6^meth^join(1)
caller^maybe^./a.py^1^(top level)^from os.path import join
caller^maybe^./a.py^2^(top level)^join(1)
caller^maybe^./b.py^1^(top level)^join(1)
caller^maybe^./c.py^2^(top level)^join,
caller^maybe^./c.py^4^(top level)^join(1)
caller^maybe^./d.py^1^(top level)^from path import join
caller^maybe^./d.py^2^f^def f(join):
caller^maybe^./d.py^3^f^join(1)
caller^maybe^./e.py^1^(top level)^from path import join
caller^maybe^./e.py^2^(top level)^join = wrap(join)
caller^maybe^./e.py^3^(top level)^join(1)
caller^maybe^./other/__init__.py^1^(top level)^from path import join' ./path.py ./a.py ./b.py ./c.py ./d.py ./e.py ./other/__init__.py
  # a method is never sure
  links meth 'caller^maybe^./path.py^5^meth^meth()
callee^maybe^./path.py:4^meth^./path.py:4^5
callee^sure^./path.py:4^join^./path.py:1^6' ./path.py
}

test_links_js_rows() {
  links_dir
  mkdir src
  cat > src/format.ts <<'JS'
export function format(v) {
  return v
}
export const Card = ({ a }) => {
  const q = `
}
`
  return format(a)
}
JS
  cat > src/view.tsx <<'JS'
import { format, Card } from './format'
const { format: pretty } = require('./format')
export { Card as Panel }

export default function View({
  items,
}: Props) {
  items.map(format)
  obj.format(1)
  /* c8 ignore */ format(1);
  /*
   * format(2)
  */ format(3);
  const n = 2
    * format()
  // format(4)
  pretty(5)
  const s = 'format(' + format(6)
  return <Card a="1" />
}
JS
  local m='caller^maybe^./src/view.tsx^' s='caller^sure^./src/view.tsx^'
  links format "
caller^sure^./src/format.ts^8^Card^return format(a)
${m}1^(top level)^import { format, Card } from './format'
${m}2^(top level)^as pretty: const { format: pretty } = require('./format')
${m}8^View^items.map(format)
${m}9^View^obj.format(1)
${s}10^View^/* c8 ignore */ format(1);
${s}13^View^*/ format(3);
${s}15^View^* format()
${m}17^View^as pretty: pretty(5)
${s}18^View^const s = 'format(' + format(6)
skip^comment^./src/view.tsx^2" ./src/format.ts ./src/view.tsx
  links Card "
${m}1^(top level)^import { format, Card } from './format'
${m}3^(top level)^also look up Panel: export { Card as Panel }
${s}19^View^return <Card a=\"1\" />
callee^sure^./src/format.ts:4^format^./src/format.ts:1^8" ./src/format.ts ./src/view.tsx
  links View "
callee^sure^./src/view.tsx:5^format^./src/format.ts:1^8
callee^sure^./src/view.tsx:5^Card^./src/format.ts:4^19" ./src/format.ts ./src/view.tsx
}

test_links_js_maybe_rules() {
  links_dir
  cat > a.ts <<'JS'
export class Store {
  save(x) {
    save(x)
  }
}
interface S {
  save(x: number): void
}
const t = `
  save(1)
  // save(2)
`
const u = <save>thing
JS
  printf 'export function put() {}\nconst x = 1 // put()\nconst r = /"/; const s = "put()"\nrun(put)\nexports.go = put\n' > b.js
  links save '
caller^maybe^./a.ts^3^save^save(x)
caller^maybe^./a.ts^7^(top level)^save(x: number): void
caller^maybe^./a.ts^10^(top level)^save(1)
caller^maybe^./a.ts^11^(top level)^// save(2)
caller^maybe^./a.ts^13^(top level)^const u = <save>thing
callee^maybe^./a.ts:2^save^./a.ts:2^3' ./a.ts
  links put '
caller^maybe^./b.js^2^(top level)^const x = 1 // put()
caller^maybe^./b.js^3^(top level)^const r = /"/; const s = "put()"
caller^maybe^./b.js^4^(top level)^run(put)
caller^maybe^./b.js^5^(top level)^also look up go: exports.go = put' ./b.js
}

# quotes that pair up by count while the name is still inside a string
test_links_two_stray_quotes() {
  links_dir
  cat > a.sh <<'SH'
say() { :; }
echo "'" 'x; say' "'"
SH
  cat > b.py <<'PY'
def say():
    pass
x = "'" + 'say()' + "'"
PY
  links say "
caller^maybe^./a.sh^2^(top level)^echo \"'\" 'x; say' \"'\"
caller^maybe^./b.py^3^(top level)^x = \"'\" + 'say()' + \"'\"" ./a.sh ./b.py
}

# callees after column-0 text in a multi-line string stay inside their function
test_links_column0_text_in_strings() {
  links_dir
  printf 'def g():\n    pass\ndef f():\n    s = """\ndef not_here\n"""\n    g()\n' > a.py
  printf 'function g() {}\nfunction f() {\n  const s = `\n}\n`\n  g()\n}\n' > b.js
  links f 'callee^sure^./a.py:3^g^./a.py:1^7' ./a.py
  links f 'callee^sure^./b.js:2^g^./b.js:1^6' ./b.js
}

# words that only look like a command position, and a parameter that hides the function
test_links_look_alike_calls() {
  links_dir
  printf 'say() { :; }\necho then say\necho ! say\nx >| say\nif ! say; then :; fi\n' > a.sh
  links say '
caller^maybe^./a.sh^2^(top level)^echo then say
caller^maybe^./a.sh^3^(top level)^echo ! say
caller^maybe^./a.sh^4^(top level)^x >| say
caller^sure^./a.sh^5^(top level)^if ! say; then :; fi' ./a.sh
  printf 'function save() {}\nfunction one(save) { save() }\nfunction two(\n  save,\n) {\n  save()\n}\nxs.map((save) => save())\n' > b.js
  links save '
caller^maybe^./b.js^2^one^function one(save) { save() }
caller^maybe^./b.js^4^two^save,
caller^maybe^./b.js^6^two^save()
caller^maybe^./b.js^8^(top level)^xs.map((save) => save())' ./b.js
}

# every line that names the function is listed, counted or the definition itself
test_links_nothing_dropped() {
  links_dir
  { printf 'say() { :; }\nsay\necho "say"\nx # say\n# say say\necho $say\nout="$(say)"; say\n'; printf 'say %01000d\n' 0
    printf 'echo tab\there say\001\n'; } > a.sh
  local got listed counted
  got="$(links_out awk say ./a.sh)" || fail "$(cat "$TMP/links.err")"
  listed="$(grep -c '^caller' <<<"$got")"; counted="$(awk -F'\t' '$1 == "skip" { n += $4 } END { print n + 0 }' <<<"$got")"
  [[ $((listed + counted + 1)) == "$(grep -cw say a.sh)" ]] || fail "listed $listed counted $counted: $got"
  [[ "$counted" == 2 ]] || fail "$got"
  awk -F'\t' '$1 == "caller" && (NF != 6 || length($6) > 100) { bad = 1 } END { exit bad }' <<<"$got" || fail "$got"
  printf 'f() { :; }\nx\000y\nf\n' > nul.sh
  # busybox awk ends a line at a NUL, which shifts its line numbers: the header of links.awk says so
  got="$(links_out awk f ./nul.sh)" || fail "$(cat "$TMP/links.err")"
  [[ "$got" == $'caller\tsure\t./nul.sh\t3\t(top level)\tf' ]] || fail "$got"
}

test_links_hard_input() {
  links_dir
  printf '\357\273\277f() { :; }\r\nf\r\n' > a.sh
  : > empty.sh
  printf 'f\n' > plain.txt
  printf 'echo <<NOEND\nf\n' > b.sh
  links f '
caller^sure^./a.sh^2^(top level)^f
caller^sure^./b.sh^2^(top level)^f' ./a.sh ./empty.sh ./plain.txt ./b.sh
  links nobody '' ./a.sh
}
