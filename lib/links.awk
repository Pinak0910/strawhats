# Finds who names a function and what it names, for `strawhats map calls`. Plain POSIX awk: no {n}, no gawk functions.
# Use: LC_ALL=C W=<name> awk -f lib/links.awk <defs> ./path...   (<defs>: the scan.awk rows, Go left out)
# Out: caller TAB sure|maybe TAB path TAB line TAB enclosing TAB text
#      callee TAB sure|maybe TAB path:line(target) TAB name TAB path:line|"N definitions" TAB first line used
#      skip   TAB comment|variable TAB path TAB lines
# Every whole-word match of W is listed, counted (skip) or is the defined name itself. "sure" needs every rule to
# hold; anything doubtful is "maybe".
#
# Missed (no row at all): names built at run time; a default import under another name; an alias of an alias, or an
# alias used in another file; an object property that renames a function ({y: x}); with busybox awk, which ends a
# line at a NUL byte, the line numbers after one shift; callees after a definition written at column 0 inside a string, which ends the function around
# it; callees of functions scan.awk does not list.
# Possible wrong "sure": a second definition scan.awk does not list; a parameter or local that hides the function in a
# form not seen here (an import over several lines, a "with ... as" target, a catch or loop parameter in JS); an import
# through a path that only happens to end like the file; a Bash script quoted by another tool's own rules (eval text).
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
# sh states: s '  e $'  d "  S $(  P (  A =(  T [[  M ((
function bad_sh(x) { return x == "s" || x == "e" || x == "d" || x == "A" || x == "T" || x == "M" }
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
    else if (c == "(") push("P")
    else if (c == ")") { if (t == "P" || t == "S" || t == "A") top-- }
    else if (two == "[[" && prev ~ /[ \t;&|(!]/) { push("T"); i++ }
    else if (two == "]]" && t == "T") { top--; i++ }
    else if (two == "<<" && prev != "<" && substr(s, i + 2, 1) != "<" && t != "M") {
      rest = substr(s, i + 2); dash = sub(/^-/, "", rest); rest = ltrim(rest); sub(/^[\\'"]/, "", rest)
      if (match(rest, /^[A-Za-z_][A-Za-z0-9_.-]*/)) { word = substr(rest, 1, RLENGTH); nh++; here[nh] = word; hdash[nh] = dash }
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
# py states: 3 """  4 '''
function read_py(s,   i, n, c, q, three) {
  n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); three = substr(s, i, 3)
    if (top) {
      if (c == "\\") i++
      else if (three == st[top]) { unsafe(open, i + 2); open = 0; top--; i += 2 }
    } else if (three == "\"\"\"" || three == "'''") { push(three); open = i; i += 2 }
    else if (c == "\"" || c == "'") {
      q = i
      for (i++; i <= n && substr(s, i, 1) != c; i++) if (substr(s, i, 1) == "\\") i++
      unsafe(q, i)
    } else if (c == "#") { unsafe(i, n); break }
  }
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

function read_file(   i, j, k, s, t, found, pending, cur) {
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
    # a heredoc only counts when its end word is found later
    for (k = cur + 1; k <= nh; k++) {
      found = 0
      for (j = i + 1; j <= n && !found; j++) { t = L[j]; if (hdash[k]) sub(/^\t+/, "", t); if (t == here[k]) found = 1 }
      if (!found) { for (j = k; j < nh; j++) { here[j] = here[j + 1]; hdash[j] = hdash[j + 1] } nh--; k-- }
    }
  }
}

# ---------- where each definition of this file starts and ends ----------
function spans(   d, e, i, k, s, t, ind, a, b, depth, first, last, limit, x, nopen, stack, isdef) {
  for (d = 1; d <= nd_[path]; d++) {
    i = dline[path, d]; FROM[d] = i; TO[d] = n; SURETO[d] = n; IND[d] = indent_of(L[i])
    # the parameter list, which may go over several lines
    HDR[d] = ""; s = L[i]; a = index(s, "(")
    if (a) {
      s = substr(s, a); depth = 0
      for (k = i; k <= n && k < i + 30; k++) {
        t = k == i ? s : L[k]; if (length(t) > 1000) break
        x = t; a = gsub(/\(/, "", x); b = gsub(/\)/, "", x); depth += a - b
        HDR[d] = HDR[d] " " t
        if (depth <= 0) break
      }
    }
  }
  if (lang == "sh") {
    for (d = 1; d <= nd_[path]; d++) {
      i = FROM[d]; s = L[i]
      t = s; sub(/[ \t]#.*$/, "", t); t = rtrim(t); x = t; a = gsub(/\{/, "", x); b = gsub(/\}/, "", x)
      if (a == b && (t ~ /\)[ \t]*\{.*\}[ \t;]*$/ || t ~ /^[ \t]*function[ \t].*\{.*\}$/)) { TO[d] = SURETO[d] = i; continue }
      limit = n + 1
      for (e = 1; e <= nd_[path]; e++) if (FROM[e] > i && IND[e] <= IND[d] && FROM[e] < limit) limit = FROM[e]
      first = last = 0
      for (k = i + 1; k < limit; k++)
        if (!ms[k] && indent_of(L[k]) == IND[d] && ltrim(L[k]) ~ /^[})]/) { if (!first) first = k; last = k }
      TO[d] = last ? last : limit - 1
      SURETO[d] = first ? first : i
    }
    return
  }
  nopen = 0; d = 1
  for (i = 1; i <= n; i++) {
    s = ltrim(L[i]); ind = indent_of(L[i])
    isdef = (d <= nd_[path] && dline[path, d] == i)
    if (s != "" && !com[i]) {
      while (nopen && ind <= IND[stack[nopen]] && (isdef || (!ms[i] && !blk[i] && s !~ /^[])}{]/))) TO[stack[nopen--]] = i - 1
      if (nopen && !ms[i] && s ~ /^}/ && ind == IND[stack[nopen]] && rtrim(s) !~ /([{(\[,]|=>)$/) TO[stack[nopen--]] = i
    }
    while (d <= nd_[path] && dline[path, d] == i) stack[++nopen] = d++
  }
}
function enclosing(i,   d, best) {
  for (d = 1; d <= nd_[path]; d++) if (FROM[d] <= i && i <= TO[d]) best = d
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
function rebound(s, i, isdefline,   from, m, w, p, t) {
  from = 1
  while (match(substr(s, from), /[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=/)) {
    p = from + RSTART - 1; m = substr(s, p, RLENGTH); from = p + RLENGTH
    if (substr(s, from, 1) == "=" || (p > 1 && substr(s, p - 1, 1) == ".") || quoted(i, p)) continue
    w = m; sub(/[ \t]*=$/, "", w)
    if (!isdefline) BAD[w] = 1
  }
  t = ltrim(s); sub(/^export[ \t]+/, "", t)
  if (!isdefline && t ~ /^(const|let|var)[ \t]+[\[{A-Za-z_$]/) {
    sub(/^(const|let|var)[ \t]+/, "", t)
    if (t ~ /^[\[{]/) { sub(/[\]}][^\]}]*$/, "", t) } else sub(/[^A-Za-z0-9_$].*$/, "", t)
    m = split(t, w_, /[^A-Za-z0-9_$]+/)
    for (p = 1; p <= m; p++) BAD[w_[p]] = 1
  }
  if (lang == "py" && match(t, /^(async[ \t]+)?for[ \t]+.*[ \t]in[ \t]/)) {
    m = split(substr(t, 1, RLENGTH), w_, /[^A-Za-z0-9_]+/)
    for (p = 2; p < m; p++) BAD[w_[p]] = 1
  }
}
function alias(x, y, i, exported,   k) {
  if (x == y || !isident(y) || y ~ /^(None|True|False|null|true|false|undefined)$/) return
  if (x != W && !((lang SUBSEP x) in nd_key)) return
  if (!(y in AL)) AL[y] = x
  if (x == W) { if (!(i in ALINE)) ALINE[i] = (exported ? "also look up " : "as ") y }
}
function read_alias(s, i,   t, from, p, x, y, exported, m, inner, part, k) {
  t = ltrim(s)
  exported = (lang == "js" && t ~ /^(export[ \t{]|module\.exports|exports\.)/) || path ~ /\/__init__\.pyi?$/
  if (!(lang == "py" && t ~ /^(except|with)[ \t(]/) && (lang == "py" || t ~ /^(import|export)[ \t{]|[{]|,[ \t]*$/)) {
    from = 1
    while (match(substr(s, from), /[A-Za-z_$][A-Za-z0-9_$]*[ \t]+as[ \t]+[A-Za-z_$][A-Za-z0-9_$]*/)) {
      p = from + RSTART - 1; m = substr(s, p, RLENGTH); from = p + RLENGTH
      if (quoted(i, p)) continue
      x = m; sub(/[ \t].*$/, "", x); y = m; sub(/^.*[ \t]/, "", y)
      BAD[y] = 1; alias(x, y, i, exported)
    }
  }
  if (lang == "js" && match(s, /[{][^{}]*[}][ \t]*=[^=>]/)) {    # { x: y } = ...
    inner = substr(s, RSTART + 1, RLENGTH - 1); sub(/[}][^}]*$/, "", inner)
    m = split(inner, part, ",")
    for (k = 1; k <= m; k++) if (part[k] ~ /^[ \t]*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*:[ \t]*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*$/) {
      x = part[k]; sub(/[ \t]*:.*$/, "", x); y = part[k]; sub(/^.*:/, "", y); alias(ltrim(x), ltrim(rtrim(y)), i, exported)
    }
  }
  sub(/^export[ \t]+/, "", t); sub(/^(const|let|var)[ \t]+/, "", t)
  if (lang == "py") sub(/[ \t]+#.*$/, "", t); else sub(/[ \t]+\/\/.*$/, "", t)
  if (t ~ /^[A-Za-z_$][A-Za-z0-9_$.]*[ \t]*=[ \t]*([A-Za-z_$][A-Za-z0-9_$]*\.)*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*;?[ \t]*$/) {
    y = t; sub(/[ \t]*=.*$/, "", y); sub(/^.*\./, "", y)
    x = t; sub(/^[^=]*=[ \t]*/, "", x); sub(/[ \t;]*$/, "", x); sub(/^.*\./, "", x)
    alias(x, y, i, exported)
  }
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
  if (index(pre, " #")) return 0
  sub_ = pre ~ /\$\($/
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
function sure_pj(i, p, name,   s, pre, a, b, c, dp, dl, text, d, x) {
  s = L[i]; pre = substr(s, 1, p - 1); b = p > 1 ? substr(s, p - 1, 1) : ""; a = substr(s, p + length(name), 1)
  if (b == "$" || b == "#" || index(pre, lang == "js" ? "//" : " #")) return 0
  c = pre; if (gsub(/'/, "", c) % 2) return 0
  c = pre; if (gsub(/"/, "", c) % 2) return 0
  if (lang == "js" && b == "<" && path !~ /\.[mc]?ts$/) {
    c = p > 2 ? substr(s, p - 2, 1) : ""
    if (!(c == "" || c ~ /[ \t({=>&|?:,\[]/) || !(a == "" || a ~ /[ \t\/>]/)) return 0
  } else {
    if (a != "(") return 0
    if (rtrim(pre) ~ /\.$/ || pre ~ /(^|[^A-Za-z0-9_$])(def|function)[ \t*]*$/) return 0
    if (ltrim(pre) == "" && i > 1 && rtrim(L[i - 1]) ~ /\.$/) return 0
    if (lang == "js" && signature(i, p + length(name))) return 0
  }
  if (name in BAD) return 0
  for (d = 1; d <= nd_[path]; d++) if (FROM[d] <= i && i <= TO[d] && HDR[d] != "") {
    text = HDR[d]
    c = occ(text, name, hat)
    while (c > 0) { if (substr(text, hat[c] + length(name), 1) != "(") return 0; c-- }
  }
  if (lang == "js" && index(s, "=>")) {    # "(save) => save()" names a parameter
    c = occ(s, name, hat)
    while (c > 0) { x = hat[c] + length(name); if (substr(s, x, 1) != "(" && substr(s, hat[c] - 1, 1) != "<") return 0; c-- }
  }
  dp = DP[lang, name]; dl = DL[lang, name]; text = defline(dp, dl)
  if (DNAME[lang, name] ~ /\./) return 0
  if (lang == "py" && text !~ /^(async[ \t]+)?(def|class)[ \t]/) return 0
  if (lang == "js" && text !~ /(^|[^A-Za-z0-9_$.])(function|const|let|var|class)([ \t*]|$)/) return 0
  if (dp != path) return indent_of(text) == 0 && (name in GOOD)
  return 1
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
function links_file(   i, d, k, s, p, key, name, m, at, best, c, use, text, inside, nw, words, y, t, x, seen, cnt, def_w) {
  if (!(path in LANG)) return
  lang = LANG[path]
  split("", BAD); split("", GOOD); split("", AL); split("", ALINE); split("", SKIPAT); split("", CFIRST); split("", CCLASS)
  split("", CORDER); split("", DEFW); ncallee = 0; ntarget = 0
  read_file()
  spans()
  for (d = 1; d <= nd_[path]; d++) {
    i = dline[path, d]; name = dname[path, d]; sub(/^class /, "", name); key = key_of(name, lang); s = L[i]
    ISDEF[path, i] = 1
    if (name == W || (lang != "sh" && substr(name, length(name) - length(W)) == "." W)) { TARGET[++ntarget] = d }
    if (key == W || name == W) DEFW[i] = 1
    # where the defined name itself stands
    p = index(s, name); if (p) p += length(name) - length(key)
    if (!p || (p > 1 && isword(substr(s, p - 1, 1))) || isword(substr(s, p + length(key), 1))) p = occ(s, key, at) ? at[1] : 0
    if (p) SKIPAT[i] = SKIPAT[i] " " key "@" p " "
  }
  if (lang != "sh") for (i = 1; i <= n; i++) {
    if (com[i] || ms[i] || blk[i] || length(L[i]) > 1000) continue
    if (read_import(L[i])) { read_alias(L[i], i); continue }
    rebound(L[i], i, (path, i) in ISDEF)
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
        if (length(s) > 1000) break
      }
    }
    for (y in AL) if (AL[y] == W && !com[i] && index(s, y)) {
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
    if (length(s) <= 1000) nw = split(s, words, /[^A-Za-z0-9_]+/)
    else nw = 0
    for (k = 1; k <= nw; k++) {
      x = words[k]
      if (x == "" || (x in seen)) continue
      seen[x] = 1
      if ((lang SUBSEP x) in nd_key) one_name(i, x, x)
      if (x in AL) one_name(i, x, AL[x])
    }
    for (x in ODD) if (index(x, lang SUBSEP) == 1) { y = substr(x, length(lang SUBSEP) + 1); if (index(s, y)) one_name(i, y, y) }
    for (y in AL) if (y ~ /\$/ && index(s, y)) one_name(i, y, AL[y])
  }
  for (c in cnt) if (cnt[c]) print "skip\t" c "\t" path "\t" cnt[c]
  for (k = 1; k <= ncallee; k++) {
    split(CORDER[k], cx, SUBSEP); d = cx[1]; name = cx[2]; i = CFIRST[CORDER[k]]
    t = nd["x", lang, name] == 1 ? DP[lang, name] ":" DL[lang, name] : nd["x", lang, name] " definitions"
    print "callee\t" (CCLASS[CORDER[k]] == "S" ? "sure" : "maybe") "\t" path ":" FROM[d] "\t" name "\t" t "\t" i
  }
  for (i = 1; i <= n; i++) delete ISDEF[path, i]
}
BEGIN { FS = "\t"; W = ENVIRON["W"] }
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
