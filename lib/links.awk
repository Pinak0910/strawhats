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
function unsafe(a, b) { if (b >= a) Q[ln] = Q[ln] a " " b ";" }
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
  n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); two = substr(s, i, 2); t = top ? st[top] : ""
    if (t == "b") { if (two == "*/") { unsafe(open, i + 1); open = 0; top--; i++; if (top) open = i + 1 } }
    else if (t == "t") {
      if (c == "\\") i++
      else if (c == "`") { top--; if (!top || st[top] != "t") { unsafe(open, i); open = 0 } }
      else if (two == "${") { push("c"); i++ }
    }
    else if (two == "//") { unsafe(i, n); break }
    else if (two == "/*") { if (!open) open = i; push("b"); blockls = (ltrim(substr(s, 1, i - 1)) == ""); i++ }
    else if (c == "`") { if (!open) open = i; push("t") }
    else if (c == "\"" || c == "'") {
      q = i
      for (i++; i <= n && substr(s, i, 1) != c; i++) if (substr(s, i, 1) == "\\") i++
      unsafe(q, i)
    }
    else if (c == "/") {    # a regular expression, if a value may start here
      before = rtrim(substr(s, 1, i - 1))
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
    else if (t == "c" && c == "}") top--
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
    ln = i; s = L[i]; Q[i] = ""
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
    if (length(s) <= 1000) {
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
function case_pattern(i, pre, rest,   k, j, c, depth) {
  for (k = i; rest ~ /\\$/ && k < n; ) { sub(/\\$/, "", rest); rest = rest L[++k] }
  if (ltrim(rest) !~ /^\|([^|]|$)/) return 0
  if (pre ~ /(^|[^$])\([ \t]*$/) return 1
  rest = pre rest
  for (j = 1; j <= length(rest); j++) {
    c = substr(rest, j, 1)
    if (c == "(") depth++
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
# is line i inside the function that holds this file's definition at line dl, and not left of it?
function held(i, dl,   d, h, ind) {
  ind = indent_of(L[dl])
  for (d = 1; d <= nd_[path]; d++) if (FROM[d] < dl && dl <= TO[d] && IND[d] < ind) h = d
  return h && FROM[h] <= i && i <= TO[h] && indent_of(L[i]) >= ind && L[FROM[h]] !~ /(^|[^A-Za-z0-9_$.])class[ \t]/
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
BEGIN {
  FS = "\t"; W = ENVIRON["W"]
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
FNR == 1 { if (path != "") links_file(); path = FILENAME; n = 0; split("", L); sub(/^\357\273\277/, "") }
{ sub(/\r$/, ""); L[++n] = $0 }
END { if (path != "" && W != "") links_file() }
