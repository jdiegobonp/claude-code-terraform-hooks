# Splits a shell command line into records for shell-walk.sh.
# Record = TYPE US text RS, with TYPE:
#   C words of one simple command (US separated), redirections removed
#   I target of an input redirection      S here-string word
#   H here-document body                  N end of a logical line
# Quoted text stays data. $(...), backticks and <(...) are scanned as commands.
BEGIN {
  US = sprintf("%c", 31); REC = sprintf("%c", 30); SQ = sprintf("%c", 39)
}
{ line[NR] = $0 }
END {
  n = 0
  S = ""; chunk = ""
  for (k = 1; k <= NR; k++) {
    start[k] = n + 1
    lineat[n + 1] = k
    n += length(line[k]) + 1
    chunk = chunk line[k] "\n"
    if (length(chunk) > 4096) { S = S chunk; chunk = "" }
  }
  S = S chunk
  N = length(S)
  I = 1
  np = 0
  scan("")
}

function emit(type, text) { printf "%s%s%s%s", type, US, text, REC }

# The value of a substitution, when it merely names a command.
function resolve(text,    part, m) {
  gsub(/^[ \t\n]+|[ \t\n]+$/, "", text)
  m = split(text, part, /[ \t]+/)
  if ((m == 2 && (part[1] == "which" || part[1] == "echo" || part[1] == "printf")) ||
      (m == 3 && ((part[1] == "command" && part[2] == "-v") || (part[1] == "type" && part[2] ~ /^-[pP]$/))))
    return part[m]
  return "$SUB"
}

# Skip a balanced (( ... )); I is on the first "(".
function skip_parens(    depth, c) {
  depth = 0
  while (I <= N) {
    c = substr(S, I, 1)
    I++
    if (c == "(") depth++
    else if (c == ")" && --depth == 0) return
  }
}

function heredocs(    k, l, t, first, after, p, last) {
  for (k = 1; k <= np; k++) {
    if (!(I in lineat)) break
    first = lineat[I]
    printf "H%s", US
    for (l = first; l <= NR; l++) {
      t = line[l]
      if (hstrip[k]) sub(/^\t+/, "", t)
      if (t == hdelim[k]) break
      printf "%s\n", line[l]
    }
    printf "%s", REC
    last = (l <= NR) ? start[l] : N + 1
    after = (l <= NR) ? start[l] + length(line[l]) + 1 : N + 1
    if (!hquoted[k]) {
      # An unquoted delimiter means substitutions in the body are executed.
      for (p = I; p < last; p++) {
        t = substr(S, p, 2)
        if (substr(t, 1, 1) == "\\") { p++; continue }
        if (t == "$(" && substr(S, p + 2, 1) != "(") { I = p + 2; np_save = np; np = 0; scan(")"); np = np_save; p = I - 1 }
        else if (substr(t, 1, 1) == "`") { I = p + 1; np_save = np; np = 0; scan("`"); np = np_save; p = I - 1 }
      }
    }
    I = after
  }
  np = 0
}

# Only reserved words so far, so "((" starts arithmetic rather than a subshell.
function at_command_start(words, nw,    k) {
  for (k = 1; k <= nw; k++)
    if (words[k] !~ /^(if|then|else|elif|while|until|do|for|!|\{|time)$/) return 0
  return 1
}

function scan(term,    words, nw, w, has, depth, quote, c, d, run, inner, from, redirect, here, delim, quoted, strip, k, out, m, part) {
  nw = 0; w = ""; has = 0; depth = 0; quote = ""; redirect = ""; here = 0
  while (I <= N) {
    c = substr(S, I, 1)
    run = substr(S, I, 256)
    if (quote == SQ) {
      k = index(run, SQ)
      if (k == 0) { w = w run; I += length(run) }
      else { w = w substr(run, 1, k - 1); I += k; quote = "" }
      continue
    }
    if (quote == "\"") {
      if (match(run, /^[^"\\$`]+/)) { w = w substr(run, 1, RLENGTH); I += RLENGTH; continue }
    } else if (match(run, /^[A-Za-z0-9_.\/=:,+-]+/)) {
      w = w substr(run, 1, RLENGTH); has = 1; I += RLENGTH; continue
    }
    d = substr(S, I + 1, 1)
    if (c == "\\") {
      if (d != "\n") { w = w d; has = 1 }
      I += 2
      continue
    }
    if (c == "$" && d == "(") {
      if (substr(S, I + 2, 1) == "(") { I++; skip_parens() }
      else { I += 2; from = I; scan(")"); w = w resolve(substr(S, from, I - 1 - from)) }
      has = 1
      continue
    }
    if (c == "`") {
      if (term == "`" && quote == "") { I++; break }
      I++; from = I; scan("`"); w = w resolve(substr(S, from, I - 1 - from)); has = 1
      continue
    }
    if (quote == "\"") {
      if (c == "\"") quote = ""
      else w = w c
      I++
      continue
    }
    if (c == "$" && d == SQ) {
      # ANSI-C quoting: a backslash escapes the next character, even a quote.
      I += 2; has = 1
      while (I <= N) {
        c = substr(S, I, 1)
        if (c == "\\") {
          c = substr(S, I + 1, 1)
          if (c == "n") c = "\n"
          else if (c == "t") c = "\t"
          else if (c == "r") c = "\r"
          w = w c
          I += 2
          continue
        }
        I++
        if (c == SQ) break
        w = w c
      }
      continue
    }
    if (c == "$" && d == "\"") { I++; continue }
    if (c == SQ || c == "\"") { quote = c; has = 1; I++; continue }

    # Everything below ends the current word.
    if (c == ">" || c == "<") {
      if (has && w ~ /^[0-9]+$/) { w = ""; has = 0 }
    }
    if (c == " " || c == "\t" || c == ">" || c == "<" || c == ";" || c == "&" || c == "|" || c == "(" || c == ")" || c == "\n") {
      if (has) {
        if (redirect == "in") emit("I", w)
        else if (redirect == "" && here) emit("S", w)
        else if (redirect == "") {
          if (w ~ /^\{[^{}]*,[^{}]*\}$/) {
            m = split(substr(w, 2, length(w) - 2), part, ",")
            for (k = 1; k <= m; k++) words[++nw] = part[k]
          } else words[++nw] = w
        }
        if (redirect == "") here = 0
        redirect = ""; w = ""; has = 0
      }
    } else if (c == "#" && !has) {
      while (I <= N && substr(S, I, 1) != "\n") I++
      continue
    } else {
      w = w c; has = 1; I++
      continue
    }

    if (c == " " || c == "\t") { I++; continue }
    if (c == "<" && d == "<") {
      if (substr(S, I + 2, 1) == "<") { I += 3; here = 1; continue }
      I += 2
      strip = 0; quoted = 0; delim = ""
      if (substr(S, I, 1) == "-") { strip = 1; I++ }
      while (substr(S, I, 1) == " " || substr(S, I, 1) == "\t") I++
      while (I <= N) {
        c = substr(S, I, 1)
        if (c == " " || c == "\t" || c == "\n" || c == ";" || c == "|" || c == "&" || c == ">" || c == ")") break
        if (c == SQ || c == "\"" || c == "\\") quoted = 1
        else delim = delim c
        I++
      }
      np++; hdelim[np] = delim; hquoted[np] = quoted; hstrip[np] = strip
      continue
    }
    if (c == "<" || c == ">") {
      if (d == "(") { I += 2; scan(")"); continue }
      I++
      while (I <= N && index(">&|", substr(S, I, 1))) I++
      redirect = (c == "<") ? "in" : "out"
      continue
    }
    if (c == "&" && d == ">") { I++; continue }

    # A command separator.
    if (c == "(" && d == "(" && at_command_start(words, nw)) { skip_parens(); continue }
    if (nw > 0) {
      out = words[1]
      for (k = 2; k <= nw; k++) out = out US words[k]
      emit("C", out)
      nw = 0
    }
    redirect = ""; here = 0
    I++
    if (c == "(") depth++
    else if (c == ")") {
      if (depth > 0) depth--
      else if (term == ")") return
    } else if (c == "\n") {
      heredocs()
      emit("N", "")
    }
  }
  if (has && redirect == "") words[++nw] = w
  else if (has && redirect == "in") emit("I", w)
  if (nw > 0) {
    out = words[1]
    for (k = 2; k <= nw; k++) out = out US words[k]
    emit("C", out)
  }
}
