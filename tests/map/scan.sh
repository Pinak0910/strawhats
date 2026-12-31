# lib/scan.awk: the function lists behind `strawhats map` (sourced by tests/map.sh, not run).

# scan_dir: a fresh folder for fixtures; cd into it
scan_dir() { cd "$(mktemp -d "$TMP/scan.XXXXXX")" || exit 1; }
# want <path> <"line name">...: the exact rows expected for one file
want() { local p="$1" r; shift; for r in "$@"; do printf '%s\t%s\t%s\n' "$p" "${r%% *}" "${r#* }"; done; }
# scans <expected> <path...>: every awk present must print exactly the expected rows, exit 0 and stay silent on stderr
scans() {
  local expect="$1" a got rc; shift
  for a in awk mawk gawk "busybox awk"; do
    command -v "${a%% *}" >/dev/null || continue
    got="$(LC_ALL=C $a -f "$REPO/lib/scan.awk" "$@" 2>"$TMP/scan.err")"; rc=$?
    [[ $rc == 0 && ! -s "$TMP/scan.err" ]] || fail "$a: exit $rc: $(cat "$TMP/scan.err")"
    [[ "$got" == "$expect" ]] || fail "$a: wanted < got >"$'\n'"$(diff <(printf '%s\n' "$expect") <(printf '%s\n' "$got"))"
  done
}

test_scan_sh() {
  scan_dir
  cat > a.sh <<'SH'
#!/usr/bin/env bash
die() { echo "$*" >&2; exit 1; }
  indented ()
  {
    :
  }
function old_style {
function with-parens() {
my::ns.func() (
arr=()
x=$()
echo "call()"
# commented() {
functional_thing
SH
  scans "$(want ./a.sh '0 sh' '2 die' '3 indented' '7 old_style' '8 with-parens' '9 my::ns.func')" ./a.sh
}

test_scan_py() {
  scan_dir
  cat > a.py <<'PY'
import os
def top(a, b=1):
    pass
async def fetch(url):
    pass
class Store(Base):
    def get(self):
        pass
    async def put[T](self, x: T):
        pass
class Plain:
    pass
class Box[T]:
    pass
x = define(1)
# def commented():
classify(x)
PY
  scans "$(want ./a.py '0 py' '2 top' '4 fetch' '6 class Store' '7 get' '9 put' '11 class Plain' '13 class Box')" ./a.py
}

test_scan_go() {
  scan_dir
  cat > a.go <<'GO'
package a

func Open(path string) (*T, error) {
func (s *Store) Get(k string) string {
func (s Store[K, V]) Put(k K, v V) {
func Map[T any](in []T) []T {
	f := func(x int) int { return x }
type T struct{}
// func Commented() {
GO
  scans "$(want ./a.go '0 go' '3 Open' '4 Get' '5 Put' '6 Map')" ./a.go
}

test_scan_js() {
  scan_dir
  cat > a.ts <<'JS'
function plain(a) {
export default async function fetchIt(url) {
function* gen() {
export class Widget extends Base {
  constructor(a, b) {
  async load(id: string): Promise<void> {
  private static $reset() {}
  get(key) { return this.m[key]; }
  render<T>(x: T) {
  if (a) {
  for (const x of y) {
  while (ok()) {
  switch (k) {
  } catch (e) {
  catch (e) {
  return (a) {
  with (o) {
  function (a) {
describe("x", function () {
items.forEach((x) => {
run(a, () => {
export const arrow = (a, b) => {
const bare = x => x + 1
let typed = async (a: number): Promise<number> => a
var fn = function () {}
const gen2 = <T,>(x: T) => x
const long = (
const longer = async (
export const Comp: React.FC<Props> = ({ a }) => {
const value = compute(a)
const sum = (a + b) * list.map(x => x)
const same = a === b
const obj = {
const call = useThing(
declare class Ambient {
export const Card = ({
const createUser = async ({
const rows = ([
const got = (await fetch(
export default class extends Base {
  #secret(a) {
  static async #load() {
  get (key) {
  set (k, v) {
  static *[Symbol.iterator]() {
exports.run = function (a) {
exports.named = function other(a) {
module.exports = function build(a) {
module.exports = (a) => {
module.exports.z = async (
Foo.prototype.bar = function
  this.on_click = e => e
window.a.b = async x => x
x.y = compute(a)
x.y === ((a) => a)
x.y += (a) => a
x.y = other
this.total = (await sum(
x[y] = function () {
a.b(c = () => {
isMap.working = (
export const CHARS: List = ([
export const Card = React.memo((props) => {
const Row = memo(function Row(props) {
const In = React.forwardRef<HTMLInputElement, Props>((props, ref) => (
const save = useCallback(async (x) => {
const Deep = memo(forwardRef(({
const Same = React.memo(Card)
const cached = useCallback(fn, [])
const total = useMemo(() => 1, [])
  get value() {
  *items() {
  public handle(x) {
  protected override foo(x) {
export abstract class Z {
const id = async<T>(x: T) => x
  else (x) {
function foo;
function_like x
JS
  scans "$(want ./a.ts '0 js' '1 plain' '2 fetchIt' '3 gen' '4 class Widget' '5 constructor' '6 load' '7 $reset' '8 get' '9 render' \
    '22 arrow' '23 bare' '24 typed' '25 fn' '26 gen2' '27 long' '28 longer' '29 Comp' '35 class Ambient' \
    '36 Card' '37 createUser' '41 secret' '42 load' '43 get' '44 set' \
    '46 exports.run' '47 exports.named' '48 build' '49 module.exports' '50 module.exports.z' '51 Foo.prototype.bar' \
    '52 this.on_click' '53 window.a.b' \
    '63 Card' '64 Row' '65 In' '66 save' '67 Deep' '71 value' '72 items' '73 handle' '74 foo' '75 class Z' '76 id')" ./a.ts
}

test_scan_language_choice() {
  scan_dir
  local f out=""
  for f in a.sh a.bash; do echo 'f() {' > $f; done
  for f in a.py a.pyi; do echo 'def f():' > $f; done
  for f in a.js a.jsx a.mjs a.cjs a.ts a.tsx a.mts a.cts; do echo 'function f() {' > $f; done
  echo 'func f() {' > a.go
  scans "$(want ./a.sh '0 sh' '1 f'; want ./a.bash '0 sh' '1 f'; want ./a.py '0 py' '1 f'; want ./a.pyi '0 py' '1 f'
    for f in js jsx mjs cjs ts tsx mts cts; do want ./a.$f '0 js' '1 f'; done; want ./a.go '0 go' '1 f')" \
    ./a.sh ./a.bash ./a.py ./a.pyi ./a.js ./a.jsx ./a.mjs ./a.cjs ./a.ts ./a.tsx ./a.mts ./a.cts ./a.go
  printf '#!/bin/sh\nf() {\n' > s1; printf '#!/usr/bin/env bash\n' > s2; printf '#! /usr/bin/env -S python3 -u\ndef f():\n' > s3
  printf '#!/usr/local/bin/node\n' > s4; printf '#!/usr/bin/perl\nf() {\n' > n1; printf '#!/usr/bin/env fish\n' > n2
  printf '#!/bin/dash\nf() {\n' > s5; printf '#!/usr/bin/nodejs\n' > s6; printf 'f() {\n' > n3; printf 'f() {\ndef g():\n' > n4.txt; : > empty.sh; echo 'x=1' > none.sh
  scans "$(want ./s1 '0 sh' '2 f'; want ./s2 '0 sh'; want ./s3 '0 py' '2 f'; want ./s4 '0 js'; want ./s5 '0 sh' '2 f'; want ./s6 '0 js'; want ./none.sh '0 sh')" \
    ./s1 ./s2 ./s3 ./s4 ./s5 ./s6 ./n1 ./n2 ./n3 ./n4.txt ./empty.sh ./none.sh
}

test_scan_hard_input() {
  scan_dir
  local long; long="$(printf '%01000d' 0)"
  printf 'def a():\r\nclass B:\r\n' > 'x=1 \t.py'
  printf 'ok() {\nbig() { echo %s; }\nlast() {' "$long" > b.sh
  printf 'f() {\n\000\001\377() {\n' > bin.sh
  printf 'function crlf\r\n' > crlf.sh
  scans "$(want ./crlf.sh '0 sh' '1 crlf')" ./crlf.sh
  printf '\357\273\277function bom() {\n' > bom.sh
  printf '\357\273\277#!/bin/sh\nf() {\n' > bomtool
  scans "$(want ./bom.sh '0 sh' '1 bom'; want ./bomtool '0 sh' '2 f')" ./bom.sh ./bomtool
  scans "$(want './x=1 \t.py' '0 py' '1 a' '2 class B'; want ./b.sh '0 sh' '1 ok' '3 last'; want ./bin.sh '0 sh' '1 f'
    want "$PWD/b.sh" '0 sh' '1 ok' '3 last')" './x=1 \t.py' ./b.sh ./bin.sh "$PWD/b.sh"
}

test_runner_stops_on_a_broken_test_file() {
  scan_dir
  mkdir -p tests/map
  cp "$REPO/tests/map.sh" "$REPO/tests/lib.sh" tests/
  echo 'test_fine() { :; }' > tests/map/a.sh
  echo 'test_broken() {' > tests/map/b.sh
  run bash tests/map.sh
  assert_rc_ne 0
  assert_has 'cannot load'
}
