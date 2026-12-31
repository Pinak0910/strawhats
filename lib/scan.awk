# Lists functions for `strawhats map`, one rule set per language. Plain POSIX awk: no {n}, no gawk functions.
# Use: LC_ALL=C awk -f lib/scan.awk ./path...    Out: <path> TAB <line> TAB <name>; line 0 names the language.
#
# Missed: methods with a signature over several lines; functions as object values or class fields; non-ASCII names;
# names made at run time; lines over 1,000 bytes; computed (a[x] =) and chained (a = b = function) assignments;
# all but the first name of "const a = ..., b = ..."; a value that starts on the next line or inside an extra "(";
# a property with a bare "(" at line end; functions wrapped in a call other than memo, forwardRef or useCallback;
# unnamed default exports; a variable whose type holds an arrow; a destructured parameter whose type opens on the
# same line; a Bash function that does not start its line.
# Wrongly listed: code inside heredocs, docstrings, block comments, template strings and quoted scripts (awk in a
# shell file); a value that only opens a bracket at line end ("const ok = (", "const x = ({").

function lang_of(path, first,   word, i, n, w) {
  if (path ~ /\.(sh|bash)$/) return "sh"
  if (path ~ /\.(py|pyi)$/) return "py"
  if (path ~ /\.(js|jsx|mjs|cjs|ts|tsx|mts|cts)$/) return "js"
  if (path ~ /\.go$/) return "go"
  if (substr(first, 1, 2) != "#!") return ""
  n = split(substr(first, 3), word, /[ \t]+/)
  for (i = 1; i <= n; i++) {
    w = word[i]; sub(/.*\//, "", w)
    if (w == "" || w == "env" || w ~ /^-/ || w ~ /=/) continue
    if (w ~ /^(ba|da|z|k|a)?sh$/) return "sh"
    if (w ~ /^python[0-9.]*$/) return "py"
    if (w ~ /^node(js)?$/) return "js"
    return ""
  }
  return ""
}
function emit(name) { print FILENAME "\t" FNR "\t" name }
# cut_match: the text the last match() found in s
function cut_match(s) { return substr(s, RSTART, RLENGTH) }
# close_paren: s starts with "("; where its ")" is, or 0 if the line ends first
function close_paren(s,   i, c, depth) {
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "(") depth++
    else if (c == ")" && --depth == 0) return i
  }
  return 0
}

function scan_sh(s,   n) {
  if (match(s, /^function[ \t]+[A-Za-z_][A-Za-z0-9_.:-]*/)) {
    n = cut_match(s); sub(/^function[ \t]+/, "", n)
    if (substr(s, RLENGTH + 1) ~ /^([ \t({]|$)/) emit(n)
  } else if (match(s, /^[A-Za-z_][A-Za-z0-9_.:-]*[ \t]*\([ \t]*\)/)) {
    n = cut_match(s); sub(/[ \t]*\(.*/, "", n); emit(n)
  }
}
function scan_py(s,   n) {
  if (match(s, /^(async[ \t]+)?def[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*[([]/)) {
    n = cut_match(s); sub(/^(async[ \t]+)?def[ \t]+/, "", n); sub(/[ \t]*[([]$/, "", n); emit(n)
  } else if (match(s, /^class[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*[(:[]/)) {
    n = cut_match(s); sub(/^class[ \t]+/, "", n); sub(/[ \t]*[(:[]$/, "", n); emit("class " n)
  }
}
# only at the start of the line, where gofmt puts a top-level func
function scan_go(s,   n) {
  if (!sub(/^func[ \t]+/, "", s)) return
  sub(/^\([^)]*\)[ \t]*/, "", s)    # the receiver
  if (match(s, /^[A-Za-z_][A-Za-z0-9_]*[ \t]*[([]/)) { n = cut_match(s); sub(/[ \t]*[([]$/, "", n); emit(n) }
}
# is what follows "name =" a function?
function js_value(r,   j) {
  # a function wrapped by React is still that function
  while (sub(/^(React\.)?(memo|forwardRef|useCallback)[ \t]*(<[^()]*>)?\([ \t]*/, "", r)) {}
  if (r ~ /^(async[ \t]+)?function([^A-Za-z0-9_$]|$)/) return 1
  if (r ~ /^async[ \t(<]/) sub(/^async[ \t]*/, "", r)
  sub(/^<[^()]*>[ \t]*/, "", r)    # generics
  if (r ~ /^[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=>/) return 1
  if (substr(r, 1, 1) != "(") return 0
  j = close_paren(r)
  if (!j) return r ~ /^\([ \t]*[{]?[ \t]*$/    # the parameters go on below
  return substr(r, j + 1) ~ /^[ \t]*(:[^;]*)?=>/
}
# name(...) { with the brace after the matching ")", so a call that takes a callback is not one
function js_method(s,   n, j) {
  # a modifier only when a name follows it: get(key) and set (k, v) are methods called get and set
  while (match(s, /^(public|private|protected|static|async|readonly|override|abstract|get|set)[ \t]+/) &&
         substr(s, RLENGTH + 1) ~ /^[A-Za-z_$#*[]/) s = substr(s, RLENGTH + 1)
  sub(/^\*[ \t]*/, "", s)
  sub(/^#/, "", s)    # private
  if (!match(s, /^[A-Za-z_$][A-Za-z0-9_$]*/)) return
  n = cut_match(s); s = substr(s, RLENGTH + 1)
  if (n ~ /^(if|for|while|switch|catch|return|function|with|else|do|try)$/) return
  sub(/^[ \t]*(<[^()]*>)?/, "", s)
  if (substr(s, 1, 1) != "(") return
  j = close_paren(s)
  if (j && substr(s, j + 1) ~ /^[ \t]*(:[^{};=]*)?\{/) emit(n)
}
# name.name = function or arrow, by its dotted name; a named function on module.exports by its own name
function js_assign(n, r) {
  sub(/[ \t]*=.*/, "", n)
  if (r ~ /^\([ \t]*$/ || !js_value(r)) return    # a bare "(" here is mostly a long expression
  if (n == "module.exports" && match(r, /^(async[ \t]+)?function([ \t]*\*[ \t]*|[ \t]+)[A-Za-z_$][A-Za-z0-9_$]*/)) {
    n = cut_match(r); sub(/^.*[ \t*]/, "", n)
  }
  emit(n)
}
function scan_js(s,   t, n, rest) {
  t = s
  while (sub(/^(export|default|declare|abstract)[ \t]+/, "", t)) {}
  if (match(t, /^(async[ \t]+)?function([ \t]*\*[ \t]*|[ \t]+)[A-Za-z_$][A-Za-z0-9_$]*/)) {
    n = cut_match(t); rest = substr(t, RLENGTH + 1); sub(/^.*[ \t*]/, "", n)
    if (rest ~ /^[ \t]*[(<]/) emit(n)
  } else if (match(t, /^class[ \t]+[A-Za-z_$][A-Za-z0-9_$]*/)) {
    n = cut_match(t); sub(/^class[ \t]+/, "", n)
    if (n !~ /^(extends|implements)$/ && substr(t, RLENGTH + 1) ~ /^([ \t<{]|$)/) emit("class " n)
  } else if (match(t, /^(const|let|var)[ \t]+[A-Za-z_$][A-Za-z0-9_$]*/)) {
    n = cut_match(t); rest = substr(t, RLENGTH + 1); sub(/^(const|let|var)[ \t]+/, "", n)
    if (sub(/^[ \t]*(:[^=]*)?=[ \t]*/, "", rest) && js_value(rest)) emit(n)
  } else if (match(t, /^[A-Za-z_$][A-Za-z0-9_$]*(\.[A-Za-z_$][A-Za-z0-9_$]*)+[ \t]*=[ \t]*/)) js_assign(cut_match(t), substr(t, RLENGTH + 1))
  else js_method(s)
}

{ sub(/\r$/, "") }
FNR == 1 { sub(/^\357\273\277/, "") }    # byte order mark
FNR == 1 { lang = lang_of(FILENAME, $0); if (lang != "") print FILENAME "\t0\t" lang }
lang == "" || length($0) > 1000 { next }
lang == "go" { scan_go($0); next }
{ line = $0; sub(/^[ \t]+/, "", line) }
lang == "sh" { scan_sh(line) }
lang == "py" { scan_py(line) }
lang == "js" { scan_js(line) }
