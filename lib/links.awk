# Finds who names a function and what it names, for `strawhats map calls`. Plain POSIX awk: no {n}, no gawk functions.
# Use: LC_ALL=C W=<name> awk -f lib/links.awk <defs> ./path...   (<defs>: the scan.awk rows, Go left out)
# Out: caller TAB sure|maybe TAB path TAB line TAB enclosing TAB text
#      callee TAB sure|maybe TAB path:line(target) TAB name TAB path:line|"N definitions" TAB first line used
#      skip   TAB comment|variable TAB path TAB lines
# Every whole-word match of W is listed, counted (skip) or is the defined name itself. "sure" needs every rule to
# hold; anything doubtful is "maybe".
#
# A Bash definition that starts inside a quoted string or a heredoc (an awk function in '...') is never sure, and a
# name that is also a shell builtin or a POSIX/coreutils command is sure only in its defining file.
#
# Py/JS names are sure only when every use of the name in the file's code is its definition, a plain call, a JSX tag
# or a one-line import; so a parameter or local that hides the function makes the whole file maybe.
#
# Missed (no row at all): names built at run time; a default import under another name; an alias of an alias, an alias
# used in another file, or one made by anything but "as", "y = x" (with "if"/"or"/"?:" choices) and "x: y" (JS); with
# busybox awk, which ends a line at a NUL byte, the line numbers after one shift; a callee that stands after the first
# 1,000 bytes of a line; callees after a definition written at column 0 inside a string, which ends the function around
# it; callees of functions scan.awk does not list.
# Possible wrong "sure": a second definition scan.awk does not list; a binding made inside a string (eval, exec); an
# import through a path that only happens to end like the file; a Bash script quoted by another tool's own rules; a
# Bash function named like any other installed command (git, awk's gawk, jq), called where it is not loaded.
# Wrong enclosing name: indentation that does not follow the blocks; a Bash function whose closing line is not at its
# own indent.
#
# DYN=1 (W empty) lists instead, one row per line, the calls that go through a run-time value (see "DYN=1" below).
# Bash: a command word, or the file of source or ".", that holds an expansion. Python and JS/TS: a callee ending in
# ")" or "]" (not a literal key, unless it is empty), or a plain name bound as a parameter or local, also "new" of one without brackets;
# getattr with a computed name; eval, exec, new Function.
# Not listed, so missed: calls held in an attribute (self.on_done()), decorators, functions only passed on, Reflect;
# Bash: a command word holding "/" ("$DIR/run", "$DIR/$name"), a command handed to a wrapper other than command,
# builtin, source, ".", exec, env, nohup, xargs, sudo, doas, timeout, nice, ionice, setsid, stdbuf, time, eval, trap, find -exec
# and "sh -c" (a project's own retry "$cmd", parallel, ssh, watch), and code inside a heredoc;
# Python and JS/TS: a value imported from another module, a name imported from require("x").same, a name also
# defined by def, function or class in the same scope, a "match ... case" capture, "(" on another line than its
# callee, tagged templates, a field inside an f-string that runs over lines, and code behind a quote or "/" in JSX
# text or a regular expression that the reader takes wrongly; the calls on a line over 1,000 bytes.
# TypeScript: in "c ? (cb: F): void => cb() : null", and in "c ? x => (cb): void => cb() : null", the typed arrow is
# not read as a function.
# Listed although the name may say what runs: a module-level alias or factory result (get_ident = _thread.get_ident).

# ---------- small helpers ----------
function isword(c) { return c ~ /[A-Za-z0-9_]/ }
function isident(s) { return s ~ /^[A-Za-z_$][A-Za-z0-9_$]*$/ }
function ltrim(s) { sub(/^[ \t]+/, "", s); return s }
function rtrim(s) { sub(/[ \t]+$/, "", s); return s }
function indent_of(s) { match(s, /^[ \t]*/); return RLENGTH }
# occ: fills at[] with where name stands in s as a whole word; returns how many
function occ(s, name, at,   n, from, i, p, len) {
  len = length(name); from = 1
  while ((i = index(substr(s, from), name)) > 0) {
    p = from + i - 1; from = p + 1
    if (p > 1 && isword(substr(s, p - 1, 1))) continue
    if (isword(substr(s, p + len, 1))) continue
    at[++n] = p
  }
  return n + 0
}
function has_word(s, name,   at) { return occ(s, name, at) > 0 }
function cut(s, max,   rest) {                  # at most max bytes, never inside a UTF-8 character (as in map.sh)
  if (length(s) <= max) return s
  rest = substr(s, max + 1, 1); s = substr(s, 1, max)
  if (rest ~ /[\200-\277]/) sub(/[\300-\377][\200-\277]*$/, "", s)
  return s
}
function show(s) {
  s = substr(s, 1, 1000)
  gsub(/\302[\200-\237]/, " ", s); gsub(/[\001-\037\177]/, " ", s)
  return rtrim(ltrim(s))
}
function key_of(name, lang) {
  sub(/^class /, "", name)
  if (lang != "sh") sub(/^.*\./, "", name)
  return name
}

# ---------- what is quoted: one reader per language, state carried from line to line in st[1..top] ----------
function push(x) { st[++top] = x }
# past column 1,000 nothing is recorded: such a line is read only for what it leaves open
function unsafe(a, b) { if (b >= a && a <= 1001) Q[ln] = Q[ln] a " " b ";" }
function quoted(i, p,   n, k, r, x) {
  n = split(Q[i], r, ";")
  for (k = 1; k < n; k++) { split(r[k], x, " "); if (p >= x[1] + 0 && p <= x[2] + 0) return 1 }
  return 0
}
# sh states: s '  e $'  d "  S $(  P (  A =(  T [[  G ( inside [[  M ((
function bad_sh(x) { return x == "s" || x == "e" || x == "d" || x == "A" || x == "T" || x == "G" || x == "M" }
function read_sh(s,   i, n, c, t, two, prev, rest, dash, word) {
  n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); two = substr(s, i, 2); t = top ? st[top] : ""; prev = i > 1 ? substr(s, i - 1, 1) : " "
    if (t == "s") { if (c == "'") top-- }
    else if (t == "e") { if (c == "\\") i++; else if (c == "'") top-- }
    else if (c == "\\") i++
    else if (two == "$(") {
      if (substr(s, i, 3) == "$((") { push("M"); i += 2 } else { push("S"); i++ }
    }
    else if (t == "d") { if (c == "\"") top-- }
    else if (two == "$'") { push("e"); i++ }
    else if (c == "'") push("s")
    else if (c == "\"") push("d")
    else if (c == "#" && prev ~ /[ \t;&|(]/) { unsafe(i, n); break }
    else if (two == "((") { push("M"); i++ }
    else if (two == "))" && t == "M") { top--; i++ }
    else if (two == "=(") { push("A"); i++ }
    else if (c == "(") push(t == "T" || t == "G" ? "G" : "P")
    else if (c == ")") { if (t == "P" || t == "S" || t == "A" || t == "G") top-- }
    else if (two == "[[" && prev ~ /[ \t;&|(!]/) { push("T"); i++ }
    else if (two == "]]" && t == "T") { top--; i++ }
    else if (two == "<<" && prev != "<" && substr(s, i + 2, 1) != "<" && t != "M") {
      rest = substr(s, i + 2); dash = sub(/^-/, "", rest); rest = ltrim(rest); word = heredoc_word(rest)
      if (word != "") { nh++; here[nh] = word; hdash[nh] = dash }
      i++
    }
    # the region that starts or ends here
    if (bad_sh(top ? st[top] : "")) { if (!open) open = i + 1 }
    else if (open) { unsafe(open, i); open = 0 }
  }
  if (open) { unsafe(open, n + 1); open = 0 }
  while (top && st[top] == "M") top--
  if (top && bad_sh(st[top])) open = 1
}
# a quoted end word runs to its closing quote, a bare one to the next blank or operator
function heredoc_word(rest,   q, j) {
  q = substr(rest, 1, 1)
  if (q == "\"" || q == "'") { rest = substr(rest, 2); j = index(rest, q); return j > 1 ? substr(rest, 1, j - 1) : "" }
  if (!match(rest, /^[^ \t;|&<>()]+/)) return ""
  rest = substr(rest, 1, RLENGTH); gsub(/[\\'"]/, "", rest)
  return rest
}
# py states: """  '''  and " or ' for a string carried on by a backslash
function read_py(s,   i, j, n, c, q, three) {
  if (!top && s !~ /["'#]/) return    # nothing on the line can start a string or a comment
  n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); three = substr(s, i, 3)
    if (top) {
      if (c == "\\") i++
      else if (substr(s, i, length(st[top])) == st[top]) { j = length(st[top]) - 1; unsafe(open, i + j); open = 0; top--; i += j }
    } else if (three == "\"\"\"" || three == "'''") { push(three); open = i; i += 2 }
    else if (c == "\"" || c == "'") {
      q = i
      for (i++; i <= n && substr(s, i, 1) != c; i++) if (substr(s, i, 1) == "\\") i++
      if (i == n + 2) { push(c); open = q } else unsafe(q, i)
    } else if (c == "#") { unsafe(i, n); break }
  }
  if (top && length(st[top]) == 1 && !(match(s, /\\+$/) && RLENGTH % 2)) { top--; unsafe(open, n + 1); open = 0 }
  if (top) { unsafe(open, n + 1); open = 1 }
}
# js states: t template  c code inside ${ }  b block comment
function read_js(s,   i, n, c, two, t, q, before, cls) {
  if (!top && s !~ /["'`\/]/) return
  n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); two = substr(s, i, 2); t = top ? st[top] : ""
    if (t == "b") { if (two == "*/") { unsafe(open, i + 1); open = 0; top--; i++; if (top && !(DYN && st[top] == "c")) open = i + 1 } }
    else if (t == "t") {
      if (c == "\\") i++
      else if (c == "`") { top--; if (!top || st[top] != "t") { unsafe(open, i); open = 0 } }
      else if (two == "${") { push("c"); i++; if (DYN) { unsafe(open, i); open = 0 } }
    }
    else if (two == "//") { unsafe(i, n); break }
    else if (two == "/*") { if (!open) open = i; push("b"); blockls = i <= 1001 && ltrim(substr(s, 1, i - 1)) == ""; i++ }
    else if (c == "`") { if (!open) open = i; push("t") }
    else if (c == "\"" || c == "'") {
      q = i
      for (i++; i <= n && substr(s, i, 1) != c; i++) if (substr(s, i, 1) == "\\") i++
      if (DYN && i == n + 1) i = q; else unsafe(q, i)
    }
    else if (c == "/") {    # a regular expression, if a value may start here
      before = rtrim(substr(s, i > 1001 ? i - 1000 : 1, i > 1001 ? 1000 : i - 1))
      if (before == "" || before ~ /[(=,:\[!&|?{;]$/ || before ~ /(^|[^A-Za-z0-9_$.])return$/) {
        q = i; cls = 0
        for (i++; i <= n; i++) {
          c = substr(s, i, 1)
          if (c == "\\") i++
          else if (c == "[") cls = 1
          else if (c == "]") cls = 0
          else if (c == "/" && !cls) break
        }
        if (i > n) i = q; else unsafe(q, i)
      }
    }
    else if (t == "c" && c == "{") push("c")
    else if (t == "c" && c == "}") { top--; if (DYN && st[top] == "t") open = i }
  }
  if (open) { unsafe(open, n + 1); open = 1 }
}

# whole-line comment: nothing but comment is on the line. blk: the line starts inside a block a line-start /* opened
function comment_line(i,   s, at) {
  s = ltrim(L[i])
  if (lang != "js") return !ms[i] && substr(s, 1, 1) == "#"
  if (blk[i]) { if (substr(s, 1, 1) != "*") return 0 }
  else if (ms[i]) return 0
  else if (substr(s, 1, 2) == "//") return 1
  else if (substr(s, 1, 2) != "/*") return 0
  else s = substr(s, 3)
  at = index(s, "*/")
  return !at || substr(s, at + 2) ~ /^[ \t]*$/
}

function read_file(   i, s, t, pending, cur) {
  top = 0; open = 0; nh = 0; blockls = 0; pending = 1
  for (i = 1; i <= n; i++) {
    ln = i; s = L[i]; Q[i] = ""; BC[i] = top && st[top] == "b"
    ms[i] = top > 0; blk[i] = 0
    if (lang == "js" && top && st[top] == "b") { ms[i] = 0; if (blockls) blk[i] = 1; else ms[i] = 1 }
    if (lang == "sh") ms[i] = top > 0 && bad_sh(st[top])
    if (pending <= nh) {    # inside a heredoc
      ms[i] = 1; Q[i] = "1 " (length(s) + 1) ";"
      t = s; if (hdash[pending]) sub(/^\t+/, "", t)
      if (t == here[pending]) pending++
      com[i] = 0; continue
    }
    cur = nh
    # a long Python or JS line is read only if it can leave something open: busybox awk is slow over one
    if (length(s) <= 1000 || DYN && (lang == "sh" || top || s ~ (lang == "py" ? "\"\"\"|'''|[\\\\]$" : "`|/[*]"))) {
      if (lang == "sh") read_sh(s); else if (lang == "py") read_py(s); else read_js(s)
    }
    com[i] = comment_line(i)
    drop_unended(cur, i, L, n)
  }
}
# a heredoc only counts when its end word is found later
function drop_unended(cur, i, src, last,   j, k, t, found) {
  for (k = cur + 1; k <= nh; k++) {
    found = 0
    for (j = i + 1; j <= last && !found; j++) { t = src[j]; if (hdash[k]) sub(/^\t+/, "", t); if (t == here[k]) found = 1 }
    if (!found) { for (j = k; j < nh; j++) { here[j] = here[j + 1]; hdash[j] = hdash[j + 1] } nh--; k-- }
  }
}
# does line l of the Bash file p start inside a quoted string or a heredoc? Read once per file. Call only after
# read_file of the current file: it reuses the reader's state.
function in_string(p, l,   s, t, i, m, cur, pending, src) {
  if (!(p in SREAD)) {
    SREAD[p] = 1
    while ((getline s < p) > 0) { sub(/\r$/, "", s); if (!m) sub(/^\357\273\277/, "", s); src[++m] = s }
    close(p)
    top = 0; open = 0; nh = 0; ln = 0; pending = 1
    for (i = 1; i <= m; i++) {
      s = src[i]
      if (pending <= nh) {
        INSTR[p, i] = 1
        t = s; if (hdash[pending]) sub(/^\t+/, "", t)
        if (t == here[pending]) pending++
        continue
      }
      if (top && bad_sh(st[top])) INSTR[p, i] = 1
      cur = nh
      if (length(s) <= 1000) read_sh(s)
      drop_unended(cur, i, src, m)
    }
  }
  return (p, l) in INSTR
}

# "}", "})", "};" and nothing else; "}: Props) {" goes on, so it closes nothing
function bare_closer(s) {
  if (lang == "py") sub(/#.*$/, "", s); else { gsub(/\/\*.*\*\//, "", s); sub(/\/\/.*$/, "", s) }
  return s ~ /^}[])};, \t]*$/
}

# ---------- where each definition of this file starts and ends ----------
function spans(   d, e, i, k, s, t, ind, a, b, first, last, limit, x, nopen, stack, isdef) {
  for (d = 1; d <= nd_[path]; d++) {
    i = dline[path, d]; FROM[d] = i; TO[d] = n; SURETO[d] = n; IND[d] = indent_of(L[i])
  }
  if (lang == "sh") {
    for (d = 1; d <= nd_[path]; d++) {
      i = FROM[d]; s = L[i]
      t = s; sub(/[ \t]#.*$/, "", t); t = rtrim(t); x = t; a = gsub(/\{/, "", x); b = gsub(/\}/, "", x)
      if (a == b && (t ~ /\)[ \t]*\{.*\}[ \t;]*$/ || t ~ /^[ \t]*function[ \t].*\{.*\}$/)) { TO[d] = SURETO[d] = ENC[d] = i; continue }
      # a definition inside a quoted program or a heredoc ends no later than the string does
      if (ms[i]) { for (k = i; k < n && ms[k + 1]; k++); TO[d] = ENC[d] = k; SURETO[d] = i; continue }
      limit = n + 1
      for (e = 1; e <= nd_[path]; e++) if (FROM[e] > i && IND[e] <= IND[d] && FROM[e] < limit) limit = FROM[e]
      first = last = 0
      for (k = i + 1; k < limit; k++)
        if (!ms[k] && indent_of(L[k]) == IND[d] && ltrim(L[k]) ~ /^[})]/) { if (!first) first = k; last = k }
      TO[d] = last ? last : limit - 1
      SURETO[d] = first ? first : i
      ENC[d] = first ? first : TO[d]
    }
    return
  }
  nopen = 0; d = 1
  for (i = 1; i <= n; i++) {
    s = ltrim(L[i]); ind = indent_of(L[i])
    isdef = (d <= nd_[path] && dline[path, d] == i)
    if (s != "" && !com[i]) {
      while (nopen && ind <= IND[stack[nopen]] && (isdef || (!ms[i] && !blk[i] && s !~ /^[])}{>]/))) TO[stack[nopen--]] = i - 1
      if (nopen && !ms[i] && ind == IND[stack[nopen]] && bare_closer(s)) TO[stack[nopen--]] = i
    }
    while (d <= nd_[path] && dline[path, d] == i) stack[++nopen] = d++
  }
}
function enclosing(i,   d, best) {
  for (d = 1; d <= nd_[path]; d++) if (FROM[d] <= i && i <= (lang == "sh" ? ENC[d] : TO[d])) best = d
  return best ? dname[path, best] : "(top level)"
}

# ---------- imports, rebound names and aliases of this file ----------
function segments(spec, seg,   m) {
  if (lang == "js") sub(/\.(js|jsx|mjs|cjs|ts|tsx|mts|cts)$/, "", spec)
  m = split(spec, seg, lang == "py" ? "[.]" : "/")
  return m
}
# does the module in an import line lead to the file that defines name?
function leads_to(spec, name,   p, a, b, na, nb, i, first, rel, dir) {
  if (nd["x", lang, name] != 1) return 0
  p = DP[lang, name]; if (p == path) return 0
  sub(/^\.\//, "", p); sub(/\.[A-Za-z]+$/, "", p); sub(/(^|\/)(index|__init__)$/, "", p)
  if (lang == "js") { if (spec !~ /^(\.|@\/|~\/)/) return 0; sub(/^([@~]\/|(\.\.?\/)+)/, "", spec) }
  else { rel = sub(/^\.+/, "", spec) }
  na = segments(spec, a); nb = split(p, b, "/")
  if (!na || na > nb) return 0
  for (i = 0; i < na; i++) if (a[na - i] != b[nb - i]) return 0
  # one bare Python word may be an installed module of the same name, unless the file is at the top or beside us
  if (lang == "py" && !rel && na == 1 && nb > 1) {
    dir = path; sub(/^\.\//, "", dir); sub(/\/?[^\/]*$/, "", dir); sub(/\/?[^\/]*$/, "", p)
    if (dir != p) return 0
  }
  return 1
}
function imported(list, spec,   m, part, i, w) {    # each name in an import list: good if it leads to its definition
  gsub(/[{}()]/, " ", list); m = split(list, part, ",")
  for (i = 1; i <= m; i++) {
    w = rtrim(ltrim(part[i])); sub(/^type[ \t]+/, "", w); sub(/[ \t;#].*$/, "", w)
    if (!isident(w)) continue
    if (part[i] !~ /[ \t]as[ \t]|:/ && leads_to(spec, w)) GOOD[w] = 1; else BAD[w] = 1
  }
}
function read_import(s,   t, spec, list, a) {    # 1 when the line is a one-line import
  t = ltrim(s)
  if (lang == "py") {
    if (t !~ /^from[ \t]+[A-Za-z0-9_.]+[ \t]+import[ \t]/) return 0
    sub(/^from[ \t]+/, "", t); spec = t; sub(/[ \t].*/, "", spec); sub(/^[^ \t]+[ \t]+import[ \t]+/, "", t); sub(/#.*/, "", t)
    imported(t, spec); return 1
  }
  if (t ~ /^import[ \t].*[ \t}]from[ \t]*["']/) {
    list = t; sub(/^import[ \t]+/, "", list); sub(/[ \t}]*from[ \t]*["'].*$/, "", list); sub(/^type[ \t]+/, "", list)
    sub(/^.*[ \t}]from[ \t]*["']/, "", t)
  } else if (t ~ /^(const|let|var)[ \t].*=[ \t]*require\([ \t]*["']/) {
    list = t; sub(/^(const|let|var)[ \t]+/, "", list); sub(/[ \t]*=[ \t]*require\(.*$/, "", list)
    sub(/^.*require\([ \t]*["']/, "", t)
    if (t !~ /^[^"']*["'][ \t]*\)[ \t;]*$/) t = "?\""    # require('x').y is not the module itself
  } else return 0
  spec = t; sub(/["'].*$/, "", spec)
  imported(list, spec); return 1
}
function known(name) { return (lang SUBSEP name) in nd_key }
function alias(x, y, i, exported) {    # AL[y]: every source of the alias y, between blanks
  if (x == y || !isident(y) || y ~ /^(None|True|False|null|true|false|undefined)$/) return
  if (x != W && !known(x)) return
  if (!(y in AL)) AL[y] = " "
  if (!index(AL[y], " " x " ")) AL[y] = AL[y] x " "
  if (x == W && !(i in ALINE)) ALINE[i] = (exported ? "also look up " : "as ") y
}
function last_part(s) { sub(/^.*\./, "", s); return s }
# "y = x", also typed, after "if"/"else", and with a choice: "y = x if a else z", "y = a ? x : z"
function assigned(t, i, exported,   y, rest, m, part, k, x) {
  if (lang == "py") sub(/^(if|elif|else|try|finally|except|case|while|for)([^A-Za-z0-9_:][^:]*)?:[ \t]*/, "", t)
  else {
    sub(/^(}[ \t]*)?else[ \t]*([{][ \t]*)?/, "", t); sub(/^if[ \t]*\(.*\)[ \t]*([{][ \t]*)?/, "", t)
    sub(/^(case[ \t][^:]*|default):[ \t]*/, "", t)
  }
  sub(/^export[ \t]+/, "", t); sub(/^(const|let|var)[ \t]+/, "", t)
  if (!match(t, /^[A-Za-z_$][A-Za-z0-9_$.]*[ \t]*/)) return
  y = last_part(rtrim(substr(t, 1, RLENGTH))); rest = substr(t, RLENGTH + 1)
  if (rest ~ /^:/) { gsub(/=>/, "->", rest); k = index(rest, "="); if (!k) return; rest = substr(rest, k) }
  if (rest !~ /^=[^=>]/) return
  rest = substr(rest, 2)
  gsub(/[ \t](if|else|or|and)[ \t]|\|\||&&|[?:;]/, "\001", rest)
  m = split(rest, part, "\001")
  for (k = 1; k <= m; k++) {
    x = rtrim(ltrim(part[k]))
    if (x ~ /^([A-Za-z_$][A-Za-z0-9_$]*\.)*[A-Za-z_$][A-Za-z0-9_$]*$/) alias(last_part(x), y, i, exported)
  }
}
function renamed(list, i, exported,   m, part, k, x, y) {    # the "x: y" items of a destructuring
  m = split(list, part, ",")
  for (k = 1; k <= m; k++) if (part[k] ~ /^[ \t]*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*:[ \t]*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*$/) {
    x = part[k]; sub(/[ \t]*:.*$/, "", x); y = part[k]; sub(/^.*:/, "", y); alias(ltrim(x), ltrim(rtrim(y)), i, exported)
  }
}
function read_alias(s, i,   t, from, p, x, y, exported, m, inner) {
  t = ltrim(s)
  exported = (lang == "js" && t ~ /^(export[ \t{]|module\.exports|exports\.)/) || path ~ /\/__init__\.pyi?$/
  if (!(lang == "py" && t ~ /^(except|with)[ \t(]/)) {
    from = 1
    while (match(substr(s, from), /[A-Za-z_$][A-Za-z0-9_$]*[ \t]+as[ \t]+[A-Za-z_$][A-Za-z0-9_$]*/)) {
      p = from + RSTART - 1; m = substr(s, p, RLENGTH); from = p + RLENGTH
      if (quoted(i, p)) continue
      x = m; sub(/[ \t].*$/, "", x); y = m; sub(/^.*[ \t]/, "", y)
      BAD[y] = 1; alias(x, y, i, exported)
    }
  }
  if (lang == "py") sub(/[ \t]+#.*$/, "", t); else sub(/[ \t]+\/\/.*$/, "", t)
  if (lang == "js" && match(s, /[{][^{}]*[}][ \t]*=[^=>]/)) {    # { x: y } = ...
    inner = substr(s, RSTART + 1, RLENGTH - 1); sub(/[}][^}]*$/, "", inner); renamed(inner, i, exported)
  } else if (lang == "js" && t ~ /^[A-Za-z0-9_$:, \t]+$/) renamed(t, i, exported)    # a line inside one
  assigned(t, i, exported)
}

# ---------- sure or maybe ----------
# the line of a definition, read from its file once
function defline(p, l,   s, i, k) {
  if (!(p in DREAD)) {
    DREAD[p] = 1
    for (k = 1; k <= nd_[p]; k++) WANT[dline[p, k]] = p
    while ((getline s < p) > 0) { i++; if (WANT[i] == p) { sub(/\r$/, "", s); if (i == 1) sub(/^\357\273\277/, "", s); DTEXT[p, i] = s } }
    close(p)
  }
  return DTEXT[p, l]
}
function sure_sh(i, p, name,   s, pre, a, b, rest, q, c, x, sub_, prev) {
  s = L[i]; pre = substr(s, 1, p - 1); a = substr(s, p + length(name), 1); rest = ltrim(substr(s, p + length(name)))
  if (index(pre, " #") || (pre ~ /\$\{[^}]*$/ && pre !~ /\$\([^}]*$/)) return 0
  sub_ = pre ~ /\$\($/
  if (case_pattern(i, pre, substr(s, p + length(name)))) return 0
  if (a != "" && a !~ /[ \t;&<>]/ && !(a == ")" && sub_)) return 0
  if (substr(rest, 1, 1) ~ /[(=]/ || (substr(rest, 1, 1) == ")" && !sub_)) return 0
  # quotes before the name must pair up, counted again from a $( that is not itself inside single quotes
  c = pre
  while ((q = index(c, "$("))) { x = substr(pre, 1, length(pre) - length(c) + q - 1); if (gsub(/'/, "", x) % 2) break; c = substr(c, q + 2) }
  x = c; if (gsub(/'/, "", x) % 2) return 0
  x = c; if (gsub(/"/, "", x) % 2) return 0
  pre = rtrim(pre)
  if (pre == "") {
    prev = i > 1 ? L[i - 1] : ""
    if (prev !~ /\\$/) return 1
    sub(/\\$/, "", prev); prev = rtrim(prev)
    return prev ~ /(&&|\|\||[|;{(])$/
  }
  if (pre ~ /[;|&({]$/) return pre !~ /([<>][&|]|\\.)$/
  # a keyword or "!" only counts where it is itself a command: "echo then say" is not a call
  if (substr(s, p - 1, 1) !~ /[ \t]/) return 0
  while (sub(/(^|[ \t;|&({)])(!|then|do|else|if|elif|while|until)$/, "&", pre)) {
    match(pre, /(!|then|do|else|if|elif|while|until)$/); pre = rtrim(substr(pre, 1, RSTART - 1))
    if (pre == "" || pre ~ /[;|&({)]$/) return 1
  }
  return 0
}
# may "name |" be the start of a case pattern? rest: what follows the name, continued lines joined
function case_pattern(i, pre, rest,   k, j, c, depth, quote) {
  for (k = i; rest ~ /\\$/ && k < n; ) { sub(/\\$/, "", rest); rest = rest L[++k] }
  if (ltrim(rest) !~ /^\|([^|]|$)/) return 0
  if (pre ~ /(^|[^$])\([ \t]*$/) return 1
  rest = pre rest
  for (j = 1; j <= length(rest); j++) {
    c = substr(rest, j, 1)
    # a quoted or escaped bracket is text
    if (c == "\\" && quote != "'") j++
    else if (quote != "") { if (c == quote) quote = "" }
    else if (c == "\"" || c == "'") quote = c
    else if (c == "(") depth++
    else if (c == ")" && --depth < 0) return 1
  }
  return 0
}
# a JS "name(...)" followed by { or : is a signature, not a call
function signature(i, p,   s, k, j, c, depth, t) {
  for (k = i; k <= n && k < i + 30; k++) {
    s = L[k]; if (length(s) > 1000) return 1
    for (j = k == i ? p : 1; j <= length(s); j++) {
      c = substr(s, j, 1)
      if (c == "(") depth++
      else if (c == ")" && --depth == 0) return ltrim(substr(s, j + 1)) ~ /^[{:]/
    }
  }
  return 0
}
function has_jsx() { return lang == "js" && path !~ /\.[mc]?ts$/ }
function jsx_tag(i, p, len,   s, c, a) {    # name stands as "<name" where a tag can start
  s = L[i]; c = p > 2 ? substr(s, p - 2, 1) : ""; a = substr(s, p + len, 1)
  return (c == "" || c ~ /[ \t({=>&|?:,\[]/) && (a == "" || a ~ /[ \t\/>]/)
}
function in_text() { return jn && J[jn] != "{" }
# JT[i]: the parts of a line inside a JSX element and outside its braces. An element not seen to end stays open.
function read_jsx(   i, j, k, len, s, c, rest, pre, from) {
  jn = 0
  for (i = 1; i <= n; i++) {
    s = L[i]; JT[i] = ""
    # "//" is text on the page when it may stand inside an element
    if (com[i] && in_text() && ltrim(s) ~ /^\/\//) com[i] = 0
    if (com[i]) continue
    from = in_text() ? 1 : 0; len = length(s)
    for (j = 1; j <= len; j++) {
      c = substr(s, j, 1)
      if (c !~ /[<{}\/]/ || quoted(i, j)) continue
      if (c == "{") J[++jn] = "{"
      else if (c == "}") { if (jn && J[jn] == "{") jn-- }
      else if (c == "<") {
        rest = substr(s, j + 1, 200); pre = rtrim(substr(s, j > 80 ? j - 80 : 1, j > 80 ? 80 : j - 1))
        if (match(rest, /^\/[A-Za-z0-9_$.:-]*/)) {
          rest = "<" substr(rest, 2, RLENGTH - 1)
          for (k = jn; k && J[k] != "{"; k--) if (J[k] == rest) { jn = k - 1; break }
        } else if (rest ~ /^([A-Za-z_$>]|$)/ && (in_text() || pre == "" || pre ~ /[(){}=,?:&|>;!]$/ || pre ~ /\[$/ ||
                   pre ~ /(^|[^A-Za-z0-9_$.])(return|default|yield|case|else)$/)) {
          match(rest, /^[A-Za-z0-9_$.:-]*/); J[++jn] = "<" substr(rest, 1, RLENGTH)
        }
      }
      else if (substr(s, j + 1, 1) == ">" && substr(s, j - 1, 1) != "<" && in_text()) jn--
      if (in_text() && !from) from = j
      else if (!in_text() && from) { JT[i] = JT[i] from " " j ";"; from = 0 }
    }
    if (from) JT[i] = JT[i] from " " (len + 1) ";"
  }
}
# may the name at p be text on the page, not code?
function jsx_text(i, p,   m, r, x, k, c) {
  m = split(JT[i], r, ";")
  for (k = 1; k < m; k++) { split(r[k], x, " "); if (p >= x[1] + 0 && p <= x[2] + 0) return 1 }
  c = substr(L[i], 1, p - 1); gsub(/=>/, "  ", c)
  return match(c, />[^>{]*$/) && !quoted(i, RSTART)
}
# is this use of the name a plain call or a JSX tag, so that it cannot bind the name to something else?
function call_form(i, p, name,   s, pre, a, b) {
  s = L[i]; pre = substr(s, 1, p - 1); b = p > 1 ? substr(s, p - 1, 1) : ""; a = substr(s, p + length(name), 1)
  if (has_jsx() && b == "<" && jsx_tag(i, p, length(name))) return 1
  if (has_jsx() && substr(pre, length(pre) - 1) == "</") return 1
  if (a != "(") return 0
  if (rtrim(pre) ~ /\.$/ || pre ~ /(^|[^A-Za-z0-9_$])(def|class|function)[ \t*]*$/) return 0
  if (ltrim(pre) == "" && i > 1 && rtrim(L[i - 1]) ~ /\.$/) return 0
  # a method written "name(...) {"; elsewhere a ":" after the call is a ternary
  if (lang == "js" && pre ~ /(^|[{,;])[ \t]*((async|static|public|private|protected|override|get|set)[ \t]+|\*[ \t]*)*$/ &&
      signature(i, p + length(name))) return 0
  return 1
}
# does the file use the name in any other way (parameter, local, value, property)?
function loose(name,   i, m, at, k) {
  if (name in LOOSE) return LOOSE[name]
  for (i = 1; i <= n; i++) {
    if (com[i] || (i in IMP) || !index(L[i], name)) continue
    m = occ(L[i], name, at)
    for (k = 1; k <= m; k++)
      if (!index(SKIPAT[i], " " name "@" at[k] " ") && !quoted(i, at[k]) && !call_form(i, at[k], name))
        return LOOSE[name] = 1
  }
  return LOOSE[name] = 0
}
function sure_pj(i, p, name,   s, pre, a, b, c, dp, dl, text) {
  s = L[i]; pre = substr(s, 1, p - 1); b = p > 1 ? substr(s, p - 1, 1) : ""; a = substr(s, p + length(name), 1)
  if (b == "$" || b == "#" || index(pre, lang == "js" ? "//" : " #")) return 0
  c = pre; if (gsub(/'/, "", c) % 2) return 0
  c = pre; if (gsub(/"/, "", c) % 2) return 0
  if (has_jsx() && b == "<") {
    if (!jsx_tag(i, p, length(name))) return 0
  } else {
    if (a != "(") return 0
    if (rtrim(pre) ~ /\.$/ || pre ~ /(^|[^A-Za-z0-9_$])(def|function)[ \t*]*$/) return 0
    if (ltrim(pre) == "" && i > 1 && rtrim(L[i - 1]) ~ /\.$/) return 0
    if (lang == "js" && signature(i, p + length(name))) return 0
    if (has_jsx() && jsx_text(i, p)) return 0
  }
  if ((name in BAD) || loose(name)) return 0
  dp = DP[lang, name]; dl = DL[lang, name]; text = defline(dp, dl)
  if (DNAME[lang, name] ~ /\./) return 0
  if (lang == "py" && text !~ /^(async[ \t]+)?(def|class)[ \t]/) return 0
  if (lang == "js" && text !~ /(^|[^A-Za-z0-9_$.])(function|const|let|var|class)([ \t*]|$)/) return 0
  if (dp != path) return indent_of(text) == 0 && (name in GOOD)
  return indent_of(text) == 0 || held(i, dl)
}
# is line i inside the block that holds this file's JS definition at line dl? The block is the innermost { } around
# it, named or not, so a callback or an IIFE holds its own names and a sibling callback does not see them. It must
# open a body (not a class or an object) and close at the indent it opened at.
function held(i, dl,   k, j, len, s, c, d, open_, before, a) {
  if (lang != "js") return 0
  if (!(path in BLOCKS)) {
    BLOCKS[path] = 1
    for (k = 1; k <= n; k++) {
      s = L[k]; len = length(s)
      if (d) { AROUND[path, k] = open_[d] }
      if (com[k] || len > 1000) continue
      for (j = 1; j <= len; j++) {
        c = substr(s, j, 1)
        if ((c != "{" && c != "}") || quoted(k, j)) continue
        if (c == "{") {
          open_[++d] = k; before = rtrim(substr(s, 1, j - 1))
          BODY[path, k] = before !~ /([=(,:\[?&|]|(^|[^A-Za-z0-9_$.])return)$/ && before !~ /(^|[^A-Za-z0-9_$.])(class|interface)[ \t]/
        } else if (d) {
          a = open_[d--]
          if (indent_of(L[a]) == indent_of(s)) CLOSE[path, a] = k
        }
      }
    }
  }
  if (!((path, dl) in AROUND)) return 0
  a = AROUND[path, dl]
  return BODY[path, a] && ((path, a) in CLOSE) && a < i && i <= CLOSE[path, a]
}
# S sure, M maybe, V shell variable, C comment
function classify(i, p, name,   s, a, b, bb, var) {
  s = L[i]; b = p > 1 ? substr(s, p - 1, 1) : ""; bb = p > 2 ? substr(s, p - 2, 1) : ""; a = substr(s, p + length(name), 1)
  if (lang == "sh" && name ~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
    var = (b == "$" && bb != "\\" && bb != "$") || (b == "{" && bb == "$") ||
          (a == "=" && substr(s, p + length(name) + 1, 1) != "=" && (b == "" || b ~ /[ \t;(&|{]/) && ltrim(s) !~ /^alias[ \t]/)
  }
  if (com[i]) {
    if (var) return "V"
    return (lang == "sh" && index(substr(s, 1, p - 1), "$(")) ? "M" : "C"
  }
  if (var) return "V"
  if (length(s) > 1000 || nd["x", lang, name] != 1 || quoted(i, p)) return "M"
  if (b ~ /[\200-\377]/ || a ~ /[\200-\377]/) return "M"
  if (lang == "sh" && ((path != DP[lang, name] && (name in STD)) || in_string(DP[lang, name], DL[lang, name]))) return "M"
  return (lang == "sh" ? sure_sh(i, p, name) : sure_pj(i, p, name)) ? "S" : "M"
}

# ---------- one file ----------
function rank(c) { return c == "S" ? 4 : c == "M" ? 3 : c == "V" ? 2 : c == "C" ? 1 : 0 }
function better(a, b) { return rank(b) > rank(a) ? b : a }
function callee(t, name, i, c,   k) {
  k = t SUBSEP name
  if (!(k in CFIRST)) { CFIRST[k] = i; CCLASS[k] = c; CORDER[++ncallee] = k }
  else CCLASS[k] = better(CCLASS[k], c)
}
function one_name(i, name, real, t_,   m, at, k, c, d, p) {
  m = occ(L[i], name, at)
  for (k = 1; k <= m; k++) {
    p = at[k]
    if (index(SKIPAT[i], " " name "@" p " ")) continue
    c = classify(i, p, name)
    if (c != "S" && c != "M") continue
    if (name != real) c = "M"
    for (d = 1; d <= ntarget; d++) {
      t_ = TARGET[d]
      if (FROM[t_] <= i && i <= TO[t_]) callee(t_, real, i, i > SURETO[t_] ? "M" : c)
    }
    if (length(L[i]) > 1000) break
  }
}
function aliased(i, y,   m, src, k) {
  m = split(AL[y], src, " ")
  for (k = 1; k <= m; k++) if (known(src[k])) one_name(i, y, src[k])
}
function links_file(   i, d, k, s, p, key, name, m, at, best, c, use, text, inside, nw, words, y, t, x, seen, cnt) {
  if (!(path in LANG)) return
  lang = LANG[path]
  split("", BAD); split("", GOOD); split("", AL); split("", ALINE); split("", SKIPAT); split("", CFIRST); split("", CCLASS)
  split("", CORDER); split("", DEFW); split("", IMP); split("", LOOSE); ncallee = 0; ntarget = 0
  read_file()
  spans()
  if (has_jsx()) read_jsx()
  for (d = 1; d <= nd_[path]; d++) {
    i = dline[path, d]; name = dname[path, d]; sub(/^class /, "", name); key = key_of(name, lang); s = L[i]
    if (name == W || (lang != "sh" && substr(name, length(name) - length(W)) == "." W)) { TARGET[++ntarget] = d }
    if (key == W || name == W) DEFW[i] = 1
    # where the defined name itself stands
    p = index(s, name); if (p) p += length(name) - length(key)
    if (!p || (p > 1 && isword(substr(s, p - 1, 1))) || isword(substr(s, p + length(key), 1))) p = occ(s, key, at) ? at[1] : 0
    if (p) SKIPAT[i] = SKIPAT[i] " " key "@" p " "
  }
  if (lang != "sh") for (i = 1; i <= n; i++) {
    if (com[i] || ms[i] || blk[i] || length(L[i]) > 1000) continue
    # a line that is only an import binds no other name
    if (read_import(L[i]) && L[i] ~ (lang == "py" ? "^[^;]*$" : "[\"'][ \t)]*;?[ \t]*(//.*)?$")) IMP[i] = 1
    read_alias(L[i], i)
  }
  cnt["comment"] = cnt["variable"] = 0
  for (i = 1; i <= n; i++) {
    s = L[i]; best = ""; use = ""
    if (index(s, W)) {
      m = occ(s, W, at)
      for (k = 1; k <= m; k++) {
        if (index(SKIPAT[i], " " W "@" at[k] " ")) continue
        best = better(best, classify(i, at[k], W))
        if (length(s) > 1000 && best == "M") break    # a skip first must not hide a later call
      }
    }
    for (y in AL) if (index(AL[y], " " W " ") && !com[i] && index(s, y)) {
      m = occ(s, y, at)
      for (k = 1; k <= m; k++) if (!index(SKIPAT[i], " " y "@" at[k] " ")) { best = better(best, "M"); use = y }
    }
    if (best == "S" || best == "M") {
      text = show(s)
      if (best == "M") { if (i in ALINE) text = ALINE[i] ": " text; else if (use != "") text = "as " use ": " text }
      print "caller\t" (best == "S" ? "sure" : "maybe") "\t" path "\t" i "\t" enclosing(i) "\t" cut(text, 100)
    } else if (best != "" && !(i in DEFW)) cnt[best == "V" ? "variable" : "comment"]++

    inside = 0
    for (d = 1; d <= ntarget; d++) if (FROM[TARGET[d]] <= i && i <= TO[TARGET[d]]) inside = 1
    if (!inside || com[i]) continue
    split("", seen)
    nw = split(substr(s, 1, 1000), words, /[^A-Za-z0-9_]+/)    # a longer line is maybe (classify)
    for (k = 1; k <= nw; k++) {
      x = words[k]
      if (x == "" || (x in seen)) continue
      seen[x] = 1
      if ((lang SUBSEP x) in nd_key) one_name(i, x, x)
      if (x in AL) aliased(i, x)
    }
    for (x in ODD) if (index(x, lang SUBSEP) == 1) { y = substr(x, length(lang SUBSEP) + 1); if (index(s, y)) one_name(i, y, y) }
    for (y in AL) if (y ~ /\$/ && index(s, y)) aliased(i, y)
  }
  for (c in cnt) if (cnt[c]) print "skip\t" c "\t" path "\t" cnt[c]
  for (k = 1; k <= ncallee; k++) {
    split(CORDER[k], cx, SUBSEP); d = cx[1]; name = cx[2]; i = CFIRST[CORDER[k]]
    t = nd["x", lang, name] == 1 ? DP[lang, name] ":" DL[lang, name] : nd["x", lang, name] " definitions"
    print "callee\t" (CCLASS[CORDER[k]] == "S" ? "sure" : "maybe") "\t" path ":" FROM[d] "\t" name "\t" t "\t" i
  }
}
# ---------- DYN=1: where calls through a run-time value are (not who they call) ----------
# Out: dyn TAB path TAB line TAB enclosing TAB text TAB caps; caps is 1 when every reason on the line is a Bash
# variable named in capitals (usually a program path).
function dyn_hit(line, caps) { if (line in LONG) return; HIT[line] = 1; if (!caps) NOCAPS[line] = 1 }

# --- Bash: a small lexer. Every command position holds a command word; a word holding an expansion is a row. ---
# frames: C top, S $(, P (, B `, K case (all code); D " , Q ' , E $' , V ${ , M (( , T [[ , A =(
function sh_code(t) { return t ~ /^[CSPBK]$/ }
function sh_push(t,   c) {
  FT[++fd] = t
  if (sh_code(t)) { CF[fd] = fd; CP[fd] = 1; MODE[fd] = ""; SKIPW[fd] = 0; OSKIP[fd] = 0; COP[fd] = 0; sh_reset(fd) }
  else CF[fd] = CF[fd - 1]
  MD[fd] = 0
  # what stands inside (( )) is not part of the word around it
  if (t == "M") { c = CF[fd]; SVON[fd] = WON[c]; SVR[fd] = WR[c]; SVX[fd] = WX[c]; SVN[fd] = WNC[c]; SVS[fd] = WSL[c] }
}
function sh_reset(f) { WON[f] = 0; WR[f] = ""; WX[f] = 0; WSL[f] = 0; WNC[f] = 0; WAR[f] = 0 }
# A word over 4,000 characters (a long quoted program) stops growing unless it may be run as code:
# copying it once for every line would make the time grow with the square of the file.
function sh_add(s,   f) {
  f = CF[fd]
  if (!WON[f]) { WON[f] = 1; WL[f] = ln }
  if (length(WR[f]) < 4000 || !(ln in LONG) && (MODE[f] == "eval" || MODE[f] == "trap" || MODE[f] == "code")) WR[f] = WR[f] s
}
# the "$" at s[i]: note the expansion on the current word, open its frame, return the last position used
function sh_dollar(s, i,   c, f, name, rest) {
  c = substr(s, i + 1, 1); f = CF[fd]
  if (substr(s, i + 1, 2) == "((") { sh_add("$(())"); WAR[f] = 1; sh_push("M"); return i + 2 }
  if (c == "(") { sh_add("$()"); WX[f] = 1; WNC[f] = 1; sh_push("S"); return i + 1 }
  if (c == "{") {
    sh_add("${"); WX[f] = 1
    rest = substr(s, i + 2, 200); sub(/^[#!]/, "", rest); match(rest, /^[A-Za-z0-9_]*/)
    if (substr(rest, 1, RLENGTH) !~ /^[A-Z_][A-Z0-9_]*$/) WNC[f] = 1
    sh_push("V"); return i + 1
  }
  if (c == "'") { sh_add("$'"); sh_push("E"); return i + 1 }
  if (c ~ /[A-Za-z_]/) {
    match(substr(s, i + 1, 200), /^[A-Za-z0-9_]+/); name = substr(s, i + 1, RLENGTH)
    sh_add("$" name); WX[f] = 1
    if (name !~ /^[A-Z_][A-Z0-9_]*$/) WNC[f] = 1
    return i + RLENGTH
  }
  if (c ~ /^[0-9@*#?!$-]$/) { sh_add("$" c); WX[f] = 1; WNC[f] = 1; return i + 1 }
  sh_add("$"); return i
}
# a word without its quotes, for the code that trap and -c carry
function dequote(w,   i, n, c, q, out) {
  n = length(w)
  for (i = 1; i <= n; i++) {
    c = substr(w, i, 1)
    if (q == "'") { if (c == "'") q = ""; else out = out c }
    else if (c == "\\") {
      c = substr(w, ++i, 1)
      if (q == "\"" && c !~ /^["\\$`]$/) out = out "\\"
      out = out c
    }
    else if (c == "\"") q = q == "" ? c : ""
    else if (c == "'" && q == "") q = c
    else if (c == "$" && q == "" && substr(w, i + 1, 1) == "'") continue
    else out = out c
  }
  return out
}
function job(text, line) { njob++; JOB[njob] = text; JLINE[njob] = line }
# does option word o of wrapper w take the next word as its value?
function takes_value(w, o,   set, i) {
  if (o ~ /^--/) return o ~ /^--(user|group|signal|kill-after|adjustment|unset|chdir|max-args|max-procs|delimiter|arg-file|replace-str|host|prompt|role|type)$/
  set = w == "sudo" || w == "doas" ? "ughpCrtUDR" : w == "xargs" ? "nPILdEsa" : w == "timeout" ? "sk" : \
        w == "nice" || w == "ionice" ? "ncpt" : w == "env" ? "uCS" : w == "exec" ? "a" : w == "stdbuf" ? "ioe" : \
        w == "source" || w == "." ? "p" : ""
  for (i = 2; i <= length(o); i++) if (index(set, substr(o, i, 1))) return i == length(o)
  return 0
}
function sh_word(   f, r, base, x, sourced) {
  f = CF[fd]
  if (!WON[f]) return
  r = WR[f]
  if (SKIPW[f]) { SKIPW[f] = 0; sh_reset(f); return }
  if (FT[f] == "K" && KPAT[f]) {
    sh_reset(f)
    if (r == "esac" && f == fd) { fd--; CP[CF[fd]] = 0 }
    return
  }
  if (MODE[f] == "case") { MODE[f] = "casein"; sh_reset(f); return }
  if (MODE[f] == "casein") { sh_reset(f); if (r == "in") { MODE[f] = ""; sh_push("K"); KPAT[fd] = 1 } return }
  if (MODE[f] == "for") { if (r == "do") { MODE[f] = ""; CP[f] = 1 } sh_reset(f); return }
  if (MODE[f] == "fname") { MODE[f] = ""; CP[f] = 1; sh_reset(f); return }
  # "coproc NAME {": the word after coproc was a name if a compound command follows it
  if (MODE[f] == "coname") { MODE[f] = ""; if (r ~ /^(\{|while|until|if|for|case|select|\[\[)$/) CP[f] = 1 }
  if (CP[f]) {
    if (MODE[f] == "wrap") {
      if (OSKIP[f]) { OSKIP[f] = 0; sh_reset(f); return }
      if (r ~ /^-/) {
        if (WRAPPER[f] == "command" && r ~ /^-[pvV]*[vV]/) { CP[f] = 0; MODE[f] = "" }
        else if (takes_value(WRAPPER[f], r)) OSKIP[f] = 1
        sh_reset(f); return
      }
      if (NPOS[f] > 0) { NPOS[f]--; sh_reset(f); return }
      if (r ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || r ~ /^\+?[0-9.]+[smhd]?$/) { sh_reset(f); return }
      MODE[f] = ""
      # what follows the file of source or "." are its arguments, whatever the file is called
      if (WRAPPER[f] ~ /^(source|\.)$/) { WRAPPER[f] = ""; sourced = 1 }
    }
    if (!sourced && r ~ /^[A-Za-z_][A-Za-z0-9_]*(\[.*\])?\+?=/) { sh_reset(f); return }
    if (r == "coproc") { COP[f] = 1; sh_reset(f); return }
    if (r ~ /^(then|do|else|elif|if|while|until|!|\{)$/) { sh_reset(f); return }
    if (r ~ /^(fi|done|\})$/) { CP[f] = 0; sh_reset(f); return }
    if (r == "esac") { CP[f] = 0; sh_reset(f); if (FT[f] == "K" && f == fd) { fd--; CP[CF[fd]] = 0 } return }
    if (r == "case" || r == "for" || r == "select" || r == "function") {
      MODE[f] = r == "case" ? "case" : r == "function" ? "fname" : "for"; CP[f] = 0; sh_reset(f); return
    }
    if (r == "[[") { sh_reset(f); CP[f] = 0; sh_push("T"); return }
    CP[f] = 0
    if ((WX[f] || (WAR[f] && r != "$(())" && r != "\"$(())\"")) && !WSL[f]) dyn_hit(WL[f], !WNC[f] && !WAR[f])
    base = r; gsub(/["'\\]/, "", base)
    if (base == "$BASH" || base == "$SHELL" || base == "${BASH}" || base == "${SHELL}") base = "bash"
    sub(/^.*\//, "", base)
    if (sourced) base = ""
    if (base ~ /^(source|\.|command|builtin|exec|env|nohup|xargs|sudo|doas|timeout|nice|ionice|setsid|stdbuf|time)$/) {
      CP[f] = 1; MODE[f] = "wrap"; WRAPPER[f] = base; NPOS[f] = base == "timeout" ? 1 : 0; OSKIP[f] = 0
    } else if (base == "eval" || base == "trap") MODE[f] = base
    else if (base ~ /^(bash|sh|zsh|dash|ksh)$/) { MODE[f] = "shell"; OSKIP[f] = 0 }
    else MODE[f] = ""
    if (COP[f]) { COP[f] = 0; if (MODE[f] == "" && r ~ /^[A-Za-z_][A-Za-z0-9_]*$/) MODE[f] = "coname" }
  } else if (MODE[f] == "eval") {
    if (WX[f] || r ~ /[$`]/) dyn_hit(WL[f], !WNC[f] && sh_caps(r))
  } else if (MODE[f] == "trap") {
    if (r !~ /^-./ && r != "--") { if (r != "-") job(dequote(r), WL[f]); MODE[f] = "" }
  } else if (MODE[f] == "shell") {
    if (OSKIP[f]) OSKIP[f] = 0
    else if (r ~ /^-[A-Za-z]*c[A-Za-z]*$/) MODE[f] = "code"
    else if (r == "-o" || r == "-O" || r == "+o") OSKIP[f] = 1
    else if (r !~ /^[-+]/) MODE[f] = ""
  } else if (MODE[f] == "code") {
    if (r !~ /^-/) { job(dequote(r), WL[f]); MODE[f] = "" }
  } else if (r ~ /^-(exec|execdir|ok|okdir)$/) CP[f] = 1
  sh_reset(f)
}
# every "$" in the word names a capital-letter variable
function sh_caps(r,   x) {
  x = r; gsub(/\$\{?[A-Z_][A-Z0-9_]*/, "", x)
  return x !~ /[$`]/
}
function sh_end() { sh_word(); CP[CF[fd]] = 1; MODE[CF[fd]] = ""; SKIPW[CF[fd]] = 0; COP[CF[fd]] = 0 }
function sh_line(s,   i, n, c, t, two, f, j, cont, rest, word, dash, k, x, found) {
  n = length(s); cont = 0
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); two = substr(s, i, 2); t = FT[fd]; f = CF[fd]
    if (t == "Q") {    # all up to the closing quote at once
      rest = substr(s, i, 200); k = index(rest, "'"); if (k) rest = substr(rest, 1, k)
      sh_add(rest); if (index(rest, "/")) WSL[f] = 1
      if (k) fd--
      i += length(rest) - 1; continue
    }
    if (t == "E") { if (c == "\\") { sh_add(two); i++ } else { sh_add(c); if (c == "'") fd-- } continue }
    if (c == "\\") {
      if (i == n) { cont = 1; break }
      sh_add(two); i++; continue
    }
    if (t == "D" || t == "V") {
      if (c == "\"") { sh_add(c); if (t == "D") fd--; else sh_push("D") }
      else if (c == "$") i = sh_dollar(s, i)
      else if (c == "`") { sh_add("``"); WX[f] = 1; WNC[f] = 1; sh_push("B") }
      else if (t == "V" && c == "}") { sh_add(c); fd-- }
      else if (t == "V" && c == "'" && FT[fd - 1] != "D") { sh_add(c); sh_push("Q") }
      else { sh_add(c); if (t == "D" && c == "/") WSL[f] = 1 }
      continue
    }
    if (t == "M") {
      if (c == "(") MD[fd]++
      else if (c == ")") {
        if (MD[fd]) MD[fd]--
        else {
          if (two == "))") i++
          WON[f] = SVON[fd]; WR[f] = SVR[fd]; WX[f] = SVX[fd]; WNC[f] = SVN[fd]; WSL[f] = SVS[fd]; fd--
        }
      }
      else if (c == "$") i = sh_dollar(s, i)
      continue
    }
    if (t == "T" || t == "A") {
      if (c == "\"") sh_push("D")
      else if (c == "'") sh_push("Q")
      else if (c == "$") i = sh_dollar(s, i)
      else if (c == "`") sh_push("B")
      else if (t == "T" && two == "]]" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t]/)) { fd--; sh_reset(CF[fd]); i++ }
      else if (t == "A" && c == ")") fd--
      else if (t == "A" && c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t(]/)) break
      continue
    }
    # code
    if (c == " " || c == "\t") sh_word()
    else if (c == "#" && !WON[f]) break
    else if (c == "'") { sh_add(c); sh_push("Q") }
    else if (c == "\"") { sh_add(c); sh_push("D") }
    else if (c == "$") i = sh_dollar(s, i)
    else if (c == "`") {
      if (t == "B") { sh_word(); fd-- }
      else { sh_add("``"); WX[f] = 1; WNC[f] = 1; sh_push("B") }
    }
    else if (c == ";" || c == "&" || c == "|") {
      if (two == "&>") { sh_word(); i += substr(s, i + 2, 1) == ">" ? 2 : 1; SKIPW[f] = 1; continue }
      sh_end()
      if (t == "K" && (two == ";;" || two == ";&")) { KPAT[f] = 1; i++; if (substr(s, i + 1, 1) == "&") i++ }
      else if (two == "&&" || two == "||" || two == "|&") i++
    }
    else if (c == "(") {
      if (WON[f] && WR[f] ~ /=$/) { sh_add("()"); sh_push("A") }
      else if (WON[f] && WR[f] ~ /[@?*+!]$/ && WR[f] !~ /^!$/) { sh_add(c); EG[f]++ }
      else {
        match(substr(s, i + 1, 200), /^[ \t]*/)
        if (substr(s, i + 1 + RLENGTH, 1) == ")") { sh_word(); CP[f] = 1; MODE[f] = ""; i += 1 + RLENGTH }
        else if (two == "((" && (CP[f] || MODE[f] == "for")) { sh_word(); sh_push("M"); i++ }
        else if (t == "K" && KPAT[f] && !WON[f]) continue
        else { sh_word(); CP[f] = 0; sh_push("P") }
      }
    }
    else if (c == ")") {
      if (EG[f] > 0) { sh_add(c); EG[f]--; continue }
      sh_word()
      # the word may have closed a case with "esac"
      t = FT[fd]; f = CF[fd]
      if (t == "K" && KPAT[f]) { KPAT[f] = 0; CP[f] = 1; MODE[f] = "" }
      else if (t == "S" || t == "P") fd--
      else { CP[f] = 1; MODE[f] = "" }
    }
    else if (c == "<" || c == ">") {
      if (WON[f] && WR[f] ~ /^([0-9]+|\{[A-Za-z_][A-Za-z0-9_]*\})$/) sh_reset(f); else sh_word()
      if (substr(s, i + 1, 1) == "(") { sh_add("<()"); sh_push("P"); i++ }
      else if (substr(s, i, 3) == "<<<") { SKIPW[f] = 1; i += 2 }
      else if (two == "<<") {
        i++
        rest = substr(s, i + 1, 200); dash = sub(/^-/, "", rest); k = length(rest); rest = ltrim(rest)
        word = heredoc_word(rest)
        if (word != "") {
          found = 0
          for (j = ln + 1; j <= n_lines && !found; j++) { x = L[j]; if (dash) sub(/^\t+/, "", x); found = x == word }
          if (found) { nh++; here[nh] = word; hdash[nh] = dash }
          SKIPW[f] = 1
        }
      }
      else { if (two == ">>" || two == ">&" || two == "<&" || two == "<>" || two == ">|") i++; SKIPW[f] = 1 }
    }
    else {
      match(substr(s, i, 200), /^[A-Za-z0-9_.,:=+-]+/)
      if (RLENGTH > 0) { sh_add(substr(s, i, RLENGTH)); i += RLENGTH - 1 }
      else { sh_add(c); if (c == "/") WSL[f] = 1 }
    }
  }
  t = FT[fd]; f = CF[fd]
  if (sh_code(t)) {
    sh_word(); t = FT[fd]; f = CF[fd]
    if (!cont && MODE[f] !~ /^(case|casein|fname)$/ && !(t == "K" && KPAT[f])) { CP[f] = 1; MODE[f] = ""; SKIPW[f] = 0; COP[f] = 0 }
  } else if (t != "M" && t != "T" && t != "A") sh_add("\n")
}
function sh_start() { fd = 0; FT[0] = "C"; CF[0] = 0; sh_push("C"); split("", EG) }
function dyn_sh(   i, s, pending, j, m, part, k, t) {
  n_lines = n; nh = 0; pending = 1; njob = 0
  sh_start()
  for (i = 1; i <= n; i++) {
    s = L[i]; ln = i
    ms[i] = pending <= nh || index("DQEAMT", FT[fd]) > 0    # for spans: the line starts inside quotes or a heredoc
    if (pending <= nh) { t = s; if (hdash[pending]) sub(/^\t+/, "", t); if (t == here[pending]) pending++; continue }
    sh_line(s)
  }
  # the code carried by trap and -c, each read afresh; it may carry more
  for (j = 1; j <= njob; j++) {
    m = split(JOB[j], part, "\n"); n_lines = 0
    sh_start()
    for (k = 1; k <= m; k++) { ln = JLINE[j] + k - 1; sh_line(part[k]) }
  }
}

# --- Python and JS/TS: tokens of the code (strings as one ", comments dropped), then scopes, then calls ---
# a line with strings as quote marks and comments as blanks; an f-string keeps what stands in its braces
function masked(i,   s, r, x, m, k, a, b, part, pre) {
  s = L[i]
  if (length(s) > 1000 || com[i]) return ""
  if (Q[i] == "") return s
  m = split(Q[i], r, ";")
  for (k = 1; k < m; k++) {
    split(r[k], x, " "); a = x[1] + 0; b = x[2] + 0
    if (b > length(s)) b = length(s)
    if (b < a) continue
    part = substr(s, a, b - a + 1)
    if ((lang == "py" && substr(part, 1, 1) == "#") || (lang == "js" && (part ~ /^\/[\/*]/ || (BC[i] && a == 1))))
      gsub(/./, " ", part)
    else {
      pre = substr(s, a > 2 ? a - 2 : 1, a > 2 ? 2 : a - 1)
      if (lang == "py" && pre ~ /(^|[^A-Za-z0-9_])[rR]?[fF]$|[fF][rR]$/) {
        part = fields(part)
      } else gsub(/./, "\"", part)
    }
    s = substr(s, 1, a - 1) part substr(s, b + 1)
  }
  return s
}
# an f-string: quote marks, but each {field} stays, in its braces
function fields(s,   i, c, d, out) {
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "{") {
      if (!d && substr(s, i + 1, 1) == "{") { out = out "\"\""; i++; continue }
      if (d++) c = " "
    } else if (c == "}" && d) { if (--d) c = " " }
    else if (!d) c = "\""
    out = out c
  }
  if (d) out = substr(out, 1, length(out) - 1) "}"
  return out
}
function tokenize(   i, s, t, first, depth, st, k) {
  nt = 0; depth = 0; split("", MT); split("", EMPTY)
  for (i = 1; i <= n; i++) {
    s = masked(i); first = !ms[i]    # a line inside a string goes on with the statement
    while (s != "") {
      if (match(s, /^[ \t\f\v]+/)) { s = substr(s, RLENGTH + 1); continue }
      t = substr(s, 1, 1)
      if (index("()[]{},;", t)) RLENGTH = 1
      else if (match(s, /^[A-Za-z_$\200-\377][A-Za-z0-9_$\200-\377]*/)) t = substr(s, 1, RLENGTH)
      else if (match(s, /^[0-9][A-Za-z0-9_.]*/)) t = "0"
      else if (match(s, /^"+/)) t = "\""
      else if (match(s, /^(===|!==|\.\.\.|\?\?=|\|\|=|&&=|=>|\?\.|==|!=|<=|>=|:=|\+=|-=|\*=|\/=|%=|&=|\|=|\^=|\+\+|--|->|\*\*|&&|\|\||\?\?)/)) t = substr(s, 1, RLENGTH)
      else { t = substr(s, 1, 1); RLENGTH = 1 }
      s = substr(s, RLENGTH + 1)
      T[++nt] = t; TL[nt] = i; TF[nt] = first; first = 0
      if (t == "\"" && RLENGTH == 2) EMPTY[nt] = 1    # "" or two single quotes
      if (t == "(" || t == "[" || t == "{") st[++depth] = nt
      else if ((t == ")" || t == "]" || t == "}") && depth) {
        # a closer closes its own kind; strays between are left unmatched
        for (k = depth; k && T[st[k]] != (t == ")" ? "(" : t == "]" ? "[" : "{"); k--) {}
        if (k) { MT[nt] = st[k]; MT[st[k]] = nt; depth = k - 1 }
      }
    }
  }
  T[0] = ""; T[nt + 1] = ""; T[nt + 2] = ""; TL[nt + 1] = n + 1; TL[0] = 0; TF[nt + 1] = 1
}
function idtok(t) { return t ~ /^[A-Za-z_$\200-\377]/ }
# words that are reserved differ by language: "async" and "of" are names in JS, "new" and "default" in Python
function keywords(   w, i, m) {
  m = split("if else for while with return class yield await import in try finally", w, " ")
  for (i = 1; i <= m; i++) KW["py", w[i]] = KW["js", w[i]] = 1
  m = split("elif def lambda and or not is except raise assert from as del global nonlocal pass async", w, " ")
  for (i = 1; i <= m; i++) KW["py", w[i]] = 1
  m = split("switch catch function new typeof delete void case do throw super static const let var export default instanceof extends", w, " ")
  for (i = 1; i <= m; i++) KW["js", w[i]] = 1
}
function name_tok(t) {
  if (!(t in NAME)) NAME[t] = idtok(t)
  return NAME[t] && !((lang, t) in KW)
}
function new_scope(parent, cls) { ++nsc; PAR[nsc] = parent; CLS[nsc] = cls; return nsc }
function span_scope(a, b,   s, k) { s = new_scope(SC[a], 0); for (k = a; k <= b && k <= nt; k++) SC[k] = s; return s }
function bound(name, s,   first) {
  for (first = 1; ; first = 0) {
    if (first || !CLS[s]) {
      if ((s, name) in PARAM) return 1
      if ((s, name) in DEF) return 0
      if ((s, name) in SET) return 1
    }
    if (!s) return 0
    s = PAR[s]
  }
}
function declared(name, s) {    # a def or import is what the name stands for
  for (;;) {
    if ((s, name) in PARAM || (s, name) in SET) return 0
    if ((s, name) in DEF) return 1
    if (!s) return 0
    s = PAR[s]
  }
}
# the ">" that closes the "<" at k, or k when none does
function angle_end(k,   j, d) {
  for (j = k; j <= nt && j < k + 80; j++) {
    if (T[j] == "<") d++
    else if (T[j] == ">") { if (!--d) return j }
    else if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) j = MT[j]
    else if (T[j] ~ /^(;|\)|\]|\})$/) break
  }
  return k
}
# is the "<" at k, in a value, sure to open a type list: "new A.B<...>" or "= <...>("? Elsewhere it may compare
function type_list(k,   j) {
  if (lang != "js") return 0
  if (T[k - 1] == "=") return 1
  for (j = k - 1; T[j - 1] == "."; j -= 2) {}
  return T[j - 1] == "new"
}
# the last token of the expression that starts at j
function expr_end(j,   k) {
  for (k = j; k <= nt; k++) {
    if ((T[k] == "(" || T[k] == "[" || T[k] == "{") && (k in MT)) k = MT[k]
    else if (T[k] == "<" && type_list(k)) k = angle_end(k)
    else if (T[k] == ")" || T[k] == "]" || T[k] == "}" || T[k] == "," || T[k] == ";") return k - 1
    if (TF[k + 1] && T[k] !~ /^(=|=>|\+|-|\*|\/|&&|\|\||\?\?|\?|:|\.|\?\.|\(|\[|\{)$/ &&
        T[k + 1] !~ /^(\+|-|\*|\/|&&|\|\||\?\?|\?|:|\.|\?\.)$/) return k
  }
  return nt
}
# the names a parameter list or a pattern binds, between the brackets at a and b
function bind_list(a, b, s, pattern,   k, want, t, typed) {
  want = 1
  for (k = a + 1; k < b; k++) {
    t = T[k]
    if (t == ",") want = 1
    else if (want && (t == "{" || t == "[") && (k in MT)) { bind_list(k, MT[k], s, 1); k = MT[k]; want = 0 }
    else if (want && t == "(" && lang == "py" && (k in MT)) { bind_list(k, MT[k], s, 1); k = MT[k]; want = 0 }
    else if (want && idtok(t)) {
      if (t ~ /^(public|private|protected|readonly|override)$/) continue
      if (pattern && T[k + 1] == ":" && lang == "js") { k++; continue }    # { key: name }
      PARAM[s, t] = 1; want = 0
    }
    else if (t == "=" || t == ":") {    # a default or a type: on to the next item
      want = 0; typed = t == ":" && lang == "js"    # in a type, every "<" opens a list
      for (k++; k < b && T[k] != ","; k++) {
        if (T[k] == "=") typed = 0
        if ((T[k] == "(" || T[k] == "[" || T[k] == "{") && (k in MT)) k = MT[k]
        else if (T[k] == "<" && (typed || type_list(k))) k = angle_end(k)
      }
      k--
    }
    else if ((t == "(" || t == "[" || t == "{") && (k in MT)) k = MT[k]
  }
}

function py_scopes(   k, j, e, b, depth, t, cur, top_, ind, stk, sind, start, a, x, s) {
  split("", INB); b = 0    # how many brackets stand around each token
  for (k = 1; k <= nt; k++) {
    if ((T[k] == ")" || T[k] == "]" || T[k] == "}") && (k in MT)) b--
    INB[k] = b
    if ((T[k] == "(" || T[k] == "[" || T[k] == "{") && (k in MT)) b++
  }
  cur = 0; top_ = 0; depth = 0
  for (k = 1; k <= nt; k++) {
    t = T[k]
    if (TF[k] && !depth && T[k - 1] != "\\") {
      ind = indent_of(L[TL[k]])
      while (top_ && ind <= sind[top_]) top_--
      cur = top_ ? stk[top_] : 0; start = k
      # a statement that opens with a bracket goes on at least until it closes
      for (e = ((t == "(" || t == "[" || t == "{") && (k in MT) ? MT[k] : k) + 1; e <= nt && !(TF[e] && T[e - 1] != "\\"); e++)
        if ((T[e] == "(" || T[e] == "[" || T[e] == "{") && (e in MT)) e = MT[e]
      a = t == "async" ? k + 1 : k
      if (T[a] == "def" || T[a] == "class") {
        DEF[cur, T[a + 1]] = 1
        s = new_scope(cur, T[a] == "class"); stk[++top_] = s; sind[top_] = ind; cur = s
        if (T[a] == "def" && T[a + 2] == "(" && ((a + 2) in MT)) bind_list(a + 2, MT[a + 2], s, 0)
      }
      if (t == "from" || t == "import") {
        for (j = k + 1; j < e; j++) if (t == "import" || T[j] == "import") break
        for (; j < e; j++) if (idtok(T[j]) && T[j] != "import" && T[j] != "as" && T[j - 1] != "." && T[j + 1] != "as")
          DEF[cur, T[j]] = 1
      } else py_targets(k, e, cur)
    }
    if (!(k in SC)) SC[k] = cur
    # only brackets that pair up, so that a stray one cannot join the rest of the file into one line
    if (k in MT) { if (t == "(" || t == "[" || t == "{") depth++; else depth-- }
  }
  for (k = 1; k <= nt; k++) {
    t = T[k]
    if (t == "for") {
      for (j = k + 1; j <= nt && T[j] != "in" && T[j] != ":"; j++)
        if (name_tok(T[j]) && T[j - 1] != "." && T[j + 1] !~ /^(\.|\[|\()$/) SET[SC[k], T[j]] = 1
    } else if (t == "as" && name_tok(T[k + 1]) && !((SC[k], T[k + 1]) in DEF)) SET[SC[k], T[k + 1]] = 1
    else if (t == "as" && (T[k + 1] == "(" || T[k + 1] == "[") && ((k + 1) in MT)) {    # with v as (a, b)
      for (j = k + 2; j < MT[k + 1]; j++)
        if (name_tok(T[j]) && T[j - 1] != "." && T[j + 1] !~ /^(\.|\[|\()$/) SET[SC[k], T[j]] = 1
    }
    else if (t == ":=" && name_tok(T[k - 1])) SET[SC[k], T[k - 1]] = 1
    else if (t == "lambda") {
      for (j = k + 1; j <= nt && T[j] != ":"; j++) if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) j = MT[j]
      # outside brackets the body ends with its logical line
      for (e = j + 1; e <= nt && !(TF[e] && (TL[e] > TL[j] + 3 || !INB[k] && T[e - 1] != "\\")); e++) {
        if ((T[e] == "(" || T[e] == "[" || T[e] == "{") && (e in MT)) e = MT[e]
        else if (T[e] ~ /^(\)|\]|\}|,)$/) break
      }
      s = span_scope(k, e - 1); bind_list(k, j, s, 0)
    }
  }
}
# "a, b = v", "a = b = v", "x: T = v", also after "if c:" on one line
function py_targets(k, e, s,   j, from, x, stop, lam) {
  from = k
  if (T[k] ~ /^(if|elif|else|while|try|finally|with|for|except|class|def|async)$/) {
    for (j = k; j < e && T[j] != ":"; j++) if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) j = MT[j]
    from = j + 1
  }
  if (T[from] == "type" && name_tok(T[from + 1])) from++    # "type X = ..." binds X
  for (j = from; j < e; j++) {
    if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) { j = MT[j]; continue }
    if (T[j] == ";") from = j + 1
    if (T[j] != "=") continue
    lam = T[j + 1] == "lambda"; stop = 0
    for (x = from; x < j; x++) {
      # an index or an argument is read, not bound
      if ((T[x] == "[" || T[x] == "(") && (x in MT) && x > from && (name_tok(T[x - 1]) || T[x - 1] == "]" || T[x - 1] == ")")) { x = MT[x]; continue }
      if (T[x] == ":") stop = 1
      if (stop || !name_tok(T[x]) || T[x - 1] == "." && x > from || T[x + 1] ~ /^(\.|\[|\()$/) continue
      if (lam) DEF[s, T[x]] = 1; else SET[s, T[x]] = 1
    }
    from = j + 1
  }
}

# what a JS value is: "def" for a function, class or require, else "set"
function js_value(j, name,   c) {
  if (T[j] == "<" && (c = angle_end(j)) > j) j = c + 1    # the type parameters of an arrow
  if (T[j] == "function" || T[j] == "class" || T[j] == "async") return "def"
  if (T[j] == "require" && T[j + 1] == "(" && ((j + 1) in MT)) {
    # require("x").y is an import of y; kept under another name, or called, it is a value like any other
    for (c = MT[j + 1] + 1; T[c] == "."; c += 2) if (T[c + 1] != name) return "set"
    return T[c] == "(" ? "set" : "def"
  }
  if (T[j] == "await" && T[j + 1] == "import") return "def"
  if (idtok(T[j]) && T[j + 1] == "=>") return "def"
  if (T[j] == "(" && (j in MT)) { c = MT[j] + 1; if (T[c] == "=>" || (T[c] == ":" && (j in ARROW))) return "def" }
  return "set"
}
function js_bind(name, s, kind) { if (kind == "def") DEF[s, name] = 1; else SET[s, name] = 1 }
function pattern_names(a, b, s,   k, t) {
  for (k = a + 1; k < b; k++) {
    t = T[k]
    if (t == "=") { for (k++; k < b && T[k] != ","; k++) if ((T[k] == "(" || T[k] == "[" || T[k] == "{") && (k in MT)) k = MT[k]; continue }
    if (name_tok(t) && T[k + 1] != ":") SET[s, t] = 1
  }
}
# the body of the function whose parameters open at k: its first token, or 0
function js_body(k,   c, p, j, m, named) {
  c = MT[k]; p = T[k - 1]
  if (T[c + 1] == "=>") return c + 2
  if (p ~ /^(if|for|while|switch|with|catch|case)$/) return 0
  named = p != "return" && (idtok(p) || p == "*" || p == "]" || p == ">" || p == "\"")    # a method or function
  if (T[c + 1] == "{") return named ? c + 1 : 0
  if (T[c + 1] != ":") return 0
  # an arrow with a return type; after "?" or any other operator the ":" is a ternary's
  if (!named && p !~ /^(return|=|\(|,|:|\[|\{|=>|\|\|=|&&=|\?\?=)$/) return 0
  if (p == "=>") {    # "c ? x => (v) : y => w": the arrow before is a ternary's branch, so its ":" is too
    j = T[k - 2] == ")" && ((k - 2) in MT) ? MT[k - 2] : k - 2
    if (T[j - 1] == "async") j--
    if (T[j - 1] == "?") return 0
  }
  for (j = c + 2; j <= nt && j < c + 80; j++) {
    if (T[j] == "=>") return j + 1
    if (T[j] == "{") { if (T[j - 1] !~ /^(:|\||&|<|,)$/) return named ? j : 0; if (j in MT) j = MT[j] }
    else if ((T[j] == "(" || T[j] == "[") && (j in MT)) j = MT[j]
    else if (T[j] == "<") j = angle_end(j)
    else if (T[j] ~ /^(;|,|=|\)|\]|\})$/) return 0
  }
  return 0
}
function js_scopes(   k, t, j, b, e, s, c, q, kind, name, nb, brace, cls) {
  for (k = 1; k <= nt; k++) SC[k] = 0
  # functions first, outer before inner, so that each token ends in its innermost one
  for (k = 1; k <= nt; k++) {
    t = T[k]
    if (t == "(" && (k in MT)) {
      b = js_body(k)
      if (!b) continue
      if (T[b - 1] == "=>") ARROW[k] = 1
      e = T[b] == "{" && (b in MT) ? MT[b] : expr_end(b)
      s = span_scope(k, e); bind_list(k, MT[k], s, 0)
    } else if (t == "=>" && idtok(T[k - 1]) && !(T[k - 2] == ":" && T[k - 3] == ")") && T[k - 2] !~ /^(\.|\||&)$/) {    # not a return type
      b = k + 1; e = T[b] == "{" && (b in MT) ? MT[b] : expr_end(b)
      s = span_scope(k - 1, e); PARAM[s, T[k - 1]] = 1
    }
  }
  nb = 0
  for (k = 1; k <= nt; k++) {
    t = T[k]; s = SC[k]
    if (t == "{") { brace[++nb] = k }
    else if (t == "}") { if (nb) nb-- }
    else if (t == "function") {    # the name of a function written as a value is its own affair
      j = T[k + 1] == "*" ? k + 2 : k + 1; c = T[k - 1] == "async" ? k - 1 : k
      if (idtok(T[j]) && (TF[c] || T[c - 1] ~ /^(;|\{|\}|\)|export|default|declare|)$/)) DEF[SC[k], T[j]] = 1
    }
    else if ((t == "class" || t == "interface") && T[k - 1] != ".") {
      if (idtok(T[k + 1])) DEF[s, T[k + 1]] = 1
      for (j = k + 1; j <= nt && j < k + 30 && T[j] != "{"; j++) {}
      cls[j] = 1
    } else if (t == "catch" && T[k + 1] == "(" && ((k + 1) in MT)) bind_list(k + 1, MT[k + 1], s, 0)
    else if (t == "import" && T[k + 1] != "(" && T[k + 1] != ".") {
      for (j = k + 1; j <= nt && j < k + 200 && T[j] != "\"" && T[j] != ";"; j++) if (name_tok(T[j])) DEF[s, T[j]] = 1
      k = j
    } else if ((t == "const" || t == "let" || t == "var") && T[k - 1] != ".") {
      for (j = k + 1; j <= nt; j++) {
        name = T[j]; c = 0
        if ((name == "{" || name == "[") && (j in MT)) { c = j; j = MT[j] }
        else if (!idtok(name)) break
        q = j + 1
        if (T[q] == ":") for (q++; q <= nt && T[q] !~ /^(=|,|;|of|in)$/ && !(TF[q] && T[q - 1] !~ /^(:|\||&)$/); q++)
          if ((T[q] == "(" || T[q] == "[" || T[q] == "{") && (q in MT)) q = MT[q]
          else if (T[q] == "<") q = angle_end(q)
        kind = "set"
        if (T[q] == "=") { NOSET[q] = 1; kind = js_value(q + 1, name) }
        if (c) { if (kind == "def" && T[q + 1] == "require") for (b = c; b < MT[c]; b++) { if (name_tok(T[b])) DEF[s, T[b]] = 1 } else pattern_names(c, MT[c], s) }
        else js_bind(name, s, kind)
        if (T[q] == "=") q = expr_end(q + 1) + 1
        if (T[q] != ",") break
        j = q
      }
    } else if ((t == "=" || t == "||=" || t == "??=" || t == "&&=") && !(k in NOSET)) {
      if (nb && (brace[nb] in cls)) continue
      if (name_tok(T[k - 1]) && T[k - 2] != "." && T[k - 2] != "?.") { if (js_value(k + 1, T[k - 1]) != "def") SET[s, T[k - 1]] = 1 }
      else if ((T[k - 1] == "]" || T[k - 1] == "}") && ((k - 1) in MT)) {
        c = MT[k - 1]
        if (TF[c] || T[c - 1] ~ /^(\(|;|\{|\})$/) pattern_names(c, k - 1, s)
      }
    } else if ((t == "of" || t == "in") && T[k - 2] == "(" && T[k - 3] == "for" && name_tok(T[k - 1])) SET[s, T[k - 1]] = 1
  }
}

# is the group that opens at m a function written in place?
function iife(m,   j, e) {
  e = MT[m]
  # the brackets of a call hold arguments, not a function written in place
  if (TL[m - 1] == TL[m] && (name_tok(T[m - 1]) || T[m - 1] == ")" || T[m - 1] == "]")) return 0
  if (T[m + 1] ~ /^(function|async|lambda)$/) return 1
  for (j = m + 1; j < e; j++) {
    if (T[j] == "=>") return 1
    if (T[j] == "(" && j == m + 1 && (T[j + 1] ~ /^(function|async|lambda)$/)) return 1
    if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) j = MT[j]
  }
  return 0
}
# "(0, a.b)(" or "(0, a["b"])(", as compiled imports are written: the name is in the text, so only a bare one counts
function interop(a, e,   j) {
  if (a + 1 == e) return T[a] == "eval" || bound(T[a], SC[a])
  for (j = a + 1; j < e; j++) {
    if ((T[j] == "." || T[j] == "?.") && idtok(T[j + 1])) j++
    else if (T[j] == "[" && T[j + 1] == "\"" && T[j + 2] == "]") j += 2
    else return 1
  }
  return 0
}
# is the ")" at p the end of "new A.B(...)" or of "(new A(...))"?
function made(p,   j) {
  if (!(p in MT)) return 0
  if (T[MT[p] + 1] == "new") return 1
  for (j = MT[p] - 1; name_tok(T[j]); j -= 2) { if (T[j - 1] == "new") return 1; if (T[j - 1] != ".") break }
  return 0
}
# does "x]" or "x)" end a value that was worked out at run time, so that "(" calls whatever it is?
function computed(p,   m, b) {
  if (!(p in MT)) return 0
  m = MT[p]; b = T[m - 1]
  if (T[p] == ")") {
    if (b ~ /^(if|while|for|switch|catch|with)$/ || (b == "await" && T[m - 2] == "for")) return 0
    if (T[m - 2] == "def" || T[m - 2] == "function" || b == "function") return 0
    if (T[m + 1] == "0" && T[m + 2] == "," && lang == "js") return interop(m + 3, p)
    return !iife(m)
  }
  if (m + 2 == p && T[m + 1] == "\"" && !((m + 1) in EMPTY)) return 0    # a literal key names what it calls; "" does not
  if (T[m - 2] == "def" || T[m - 2] == "class") return 0    # type parameters
  if (name_tok(b)) return 1
  return b == ")" || b == "]" || b == "}" || b == "\"" || b == "?." || b == "this" || b == "super"
}
function signature_tok(p, k,   c, q) {
  if (!(k in MT)) return 0
  c = MT[k]; q = T[p - 1]
  if (T[c + 1] == "{" && TL[c + 1] == TL[c]) return 1
  if (T[c + 1] != ":") return 0
  return q ~ /^(\{|,|;|\}|\*|static|async|get|set|public|private|protected|readonly|override|abstract|export|declare)$/ ||
         (TF[p] && q != "?" && q != ":")
}
function getattr_dyn(k,   j) {
  if (TL[k + 1] > TL[k]) return 1
  for (j = k + 1; j <= nt && T[j] != "," && T[j] != ")"; j++) if ((T[j] == "(" || T[j] == "[" || T[j] == "{") && (j in MT)) j = MT[j]
  if (T[j] != ",") return 0
  return !(T[j + 1] == "\"" && (T[j + 2] == "," || T[j + 2] == ")"))
}
# TS "name<T>(": the token before the type arguments, or p itself
function before_generics(p,   j, d) {
  for (j = p; j > 1 && j > p - 40 && TL[j] == TL[p]; j--) {
    if (T[j] == ">") d++
    else if (T[j] == "<") { if (!--d) return name_tok(T[j - 1]) || T[j - 1] == "]" ? j - 1 : p }
    else if (!(idtok(T[j]) || T[j] ~ /^(,|\.|\[|\]|\||&|"|\{|\}|:|;|\?)$/)) return p
  }
  return p
}
function dyn_call(k,   p, t, q, o, hit) {
  p = k - 1
  if (T[p] == "?.") p--
  if (lang == "js") {
    if (T[p] == "!" && (T[p - 1] == ")" || T[p - 1] == "]" || name_tok(T[p - 1]))) p--
    if (T[p] == ">") p = before_generics(p)
  }
  if (p < 1 || TL[p] != TL[k]) return
  t = T[p]; q = T[p - 1]
  if (t == ")" || t == "]") {
    if (!computed(p)) return
    if (lang == "js" && t == "]" && signature_tok(p, k)) {
      o = T[MT[p] - 1]
      if (!name_tok(o) && o != ")" && o != "]") return
      if (TF[MT[p] - 1]) return
    }
    hit = 1
  } else if (!name_tok(t)) return
  else if (q == "." || q == "?.") {
    o = p - 2
    if (t != "call" && t != "apply") return
    if (T[o] == ")" && made(o)) return
    if (T[o] == ")" || T[o] == "]") hit = computed(o)
    else hit = lang == "js" && name_tok(T[o]) && T[o - 1] != "." && T[o - 1] != "?." && bound(T[o], SC[o])
  }
  else if (q == "def" || q == "function" || q == "class" || (q == "*" && T[p - 2] == "function")) return
  else if (lang == "js" && signature_tok(p, k)) return
  else if (t == "getattr" && lang == "py") hit = getattr_dyn(k)
  else if (t == "eval" || t == "exec") hit = !declared(t, SC[k])
  else if (t == "Function" && lang == "js") hit = 1
  else hit = bound(t, SC[k])
  if (hit) dyn_hit(TL[k], 0)
}
# "new x", "new (a || b)" and "new h[k]" call what they name without "("
function dyn_new(k,   j, c) {
  if (T[k - 1] == ".") return
  j = k + 1
  if (T[j] == "(" && (j in MT)) j = MT[j]
  else if (!name_tok(T[j])) return
  for (;;) {
    if (T[j + 1] == ".") j += 2
    else if (T[j + 1] == "[" && ((j + 1) in MT)) j = MT[j + 1]
    else break
  }
  c = T[j + 1]
  if (c == "(" || c == "<" || c == "=>" || c == "{") return    # "(" is dyn_call's; the rest are types
  if (c == ":" && (TF[k] || T[k - 1] ~ /^(\{|;|,)$/)) return    # a construct signature
  if (T[j] == ")" || T[j] == "]") { if (computed(j)) dyn_hit(TL[k], 0) }
  else if (j == k + 1 && bound(T[j], SC[j])) dyn_hit(TL[k], 0)
}
function dyn_pj(   k) {
  read_file()
  split("", T); split("", TL); split("", TF); split("", SC); split("", PAR); split("", CLS); split("", DEF); split("", SET)
  split("", PARAM); split("", NOSET); split("", ARROW); nsc = 0
  tokenize()
  if (lang == "py") py_scopes(); else js_scopes()
  for (k = 2; k <= nt; k++) if (T[k] == "(") dyn_call(k)
  if (lang == "js") for (k = 1; k <= nt; k++) if (T[k] == "new") dyn_new(k)
}

function dyn_file(   i, any, re, d, top, open_) {
  split("", ms)
  if (!(path in LANG)) return
  lang = LANG[path]; split("", HIT); split("", NOCAPS); split("", LONG)
  for (i = 1; i <= n; i++) if (length(L[i]) > 1000) LONG[i] = 1
  # a file with none of these can hold no row
  re = lang == "sh" ? "[$`]" : lang == "js" ? "[(]|new " : "[(]"
  for (i = 1; i <= n && !any; i++) if (L[i] ~ re) any = 1
  if (!any) return
  if (lang == "sh") dyn_sh(); else dyn_pj()
  any = 0
  for (i in HIT) any = 1
  if (!any) return
  spans()
  # as enclosing(), in one pass over the file: a generated file has thousands of rows and of functions
  d = 1; top = 0
  for (i = 1; i <= n; i++) {
    while (d <= nd_[path] && FROM[d] <= i) open_[++top] = d++
    if (!(i in HIT)) continue
    while (top && (lang == "sh" ? ENC[open_[top]] : TO[open_[top]]) < i) top--
    print "dyn\t" path "\t" i "\t" (top ? dname[path, open_[top]] : "(top level)") "\t" cut(show(L[i]), 100) "\t" (i in NOCAPS ? 0 : 1)
  }
}

BEGIN {
  FS = "\t"; W = ENVIRON["W"]; DYN = ENVIRON["DYN"]
  if (DYN) keywords()
  # Bash builtins, then POSIX utilities and coreutils
  m = split("alias bg bind break builtin caller cd command compgen complete compopt continue declare dirs disown echo " \
    "enable eval exec exit export false fc fg getopts hash help history jobs kill let local logout mapfile popd printf " \
    "pushd pwd read readarray readonly return set shift shopt source suspend test times trap true type typeset ulimit " \
    "umask unalias unset wait " \
    "admin ar arch asa at awk b2sum base32 base64 basename basenc batch bc c99 cal cat cflow chcon chgrp chmod chown " \
    "chroot cksum cmp comm compress cp crontab csplit ctags cut cxref date dd delta df diff dircolors dirname du ed " \
    "env ex expand expr factor file find fmt fold fuser gencat get getconf gettext grep groups head hostid iconv id " \
    "install ipcrm ipcs join lex link ln locale localedef logger logname lp ls m4 mailx make man md5sum mesg mkdir " \
    "mkfifo mknod mktemp more mv newgrp nice nl nm nohup nproc numfmt od paste patch pathchk pax pinky pr printenv " \
    "prs ps ptx qalter qdel qhold qmove qmsg qrerun qrls qselect qsig qstat qsub readlink realpath renice rm rmdel " \
    "rmdir runcon sact sccs sed seq sh sha1sum sha224sum sha256sum sha384sum sha512sum shred shuf sleep sort split " \
    "stat stdbuf strings strip stty sum sync tabs tac tail talk tee time timeout touch tput tr truncate tsort tty " \
    "uname uncompress unexpand unget uniq unlink uptime users uucp uudecode uuencode uustat uux val vdir vi wc what " \
    "who whoami write xargs xgettext yacc yes zcat dir msgfmt ngettext", w, " ")
  for (i = 1; i <= m; i++) STD[w[i]] = 1
}
FILENAME == ARGV[1] {
  if ($2 == "0") { if ($3 != "go") LANG[$1] = $3; next }
  if (!($1 in LANG)) next
  lg = LANG[$1]; nm = $3; sub(/^class /, "", nm); k = key_of($3, lg)
  dline[$1, ++nd_[$1]] = $2 + 0; dname[$1, nd_[$1]] = $3
  nd["x", lg, k]++; nd_key[lg, k] = 1; DP[lg, k] = $1; DL[lg, k] = $2 + 0; DNAME[lg, k] = nm
  if (k !~ /^[A-Za-z0-9_]+$/) ODD[lg, k] = 1
  next
}
function one_file() { if (DYN) dyn_file(); else if (W != "") links_file() }
FNR == 1 { if (path != "") one_file(); path = FILENAME; n = 0; split("", L); sub(/^\357\273\277/, "") }
{ sub(/\r$/, ""); L[++n] = $0 }
END { if (path != "") one_file() }
