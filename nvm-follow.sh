# nvm-follow: switch Node with nvm when you cd, from .nvmrc, .node-version or package.json "engines".
# Source it after nvm.sh, in bash or zsh:   . /path/to/nvm-follow.sh
# Project files are only ever read as text. Nothing is installed and nothing in them is run.

# The nearest directory that says which Node it wants. Prints "file<TAB>value".
_nvmf_find() {
  local dir="$PWD" value name
  while :; do
    for name in .nvmrc .node-version; do
      if [ -f "$dir/$name" ]; then
        value=$(command awk '{ sub(/#.*/, ""); gsub(/^[ \t\r]+|[ \t\r]+$/, ""); if ($0 != "" && $0 !~ /=/) { print; exit } }' "$dir/$name" 2>/dev/null)
        if [ -n "$value" ]; then printf '%s\t%s\n' "$dir/$name" "$value"; return 0; fi
      fi
    done
    if [ -f "$dir/package.json" ]; then
      value=$(_nvmf_engines "$dir/package.json")
      if [ -n "$value" ]; then printf '%s\t%s\n' "$dir/package.json" "$value"; return 0; fi
    fi
    [ -z "$dir" ] || [ "$dir" = / ] && return 1
    dir="${dir%/*}"
    [ -n "$dir" ] || dir=/
  done
}

# The value of engines.node in a package.json, read without Node or jq.
_nvmf_engines() {
  LC_ALL=C command awk '
    { text = text $0 "\n" }
    END {
      n = length(text); depth = 0
      for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (c == "\"") {
          s = ""
          for (i++; i <= n; i++) {
            c = substr(text, i, 1)
            if (c == "\\") { i++; s = s substr(text, i, 1); continue }
            if (c == "\"") break
            s = s c
          }
          j = i + 1
          while (j <= n && substr(text, j, 1) ~ /[ \t\r\n]/) j++
          if (substr(text, j, 1) == ":") key[depth] = s
          else if (depth == 2 && key[1] == "engines" && key[2] == "node" && inside) { print s; exit }
        }
        else if (c == "{" || c == "[") { depth++; if (depth == 2) inside = (c == "{" && key[1] == "engines"); key[depth] = "" }
        else if (c == "}" || c == "]") { depth--; if (depth < 2) inside = 0 }
        else if (c == ",") key[depth] = ""
      }
    }' "$1" 2>/dev/null
}

# Reads versions (vX.Y.Z, one per line) and prints the highest one inside the npm-style range $1.
_nvmf_best() {
  LC_ALL=C NVMF_RANGE="$1" command awk '
    function num(a, b, c) { return a * 1000000000000 + b * 1000000 + c }
    # "18.2" -> P[1..3], returns how many parts were given (x and * end the version)
    function parts(v, P,   a, k, i) {
      sub(/^[v=]+/, "", v); sub(/[-+].*$/, "", v)
      P[1] = P[2] = P[3] = 0
      k = split(v, a, ".")
      for (i = 1; i <= k && i <= 3; i++) {
        if (a[i] == "x" || a[i] == "X" || a[i] == "*") return i - 1
        if (a[i] !~ /^[0-9]+$/) { bad = 1; return 0 }
        P[i] = a[i] + 0
      }
      return i - 1
    }
    # The first version after everything that starts with the first k parts of P.
    function after(P, k) {
      if (k == 1) return num(P[1] + 1, 0, 0)
      if (k == 2) return num(P[1], P[2] + 1, 0)
      return num(P[1], P[2], P[3] + 1)
    }
    function add(s, op, val) { nc[s]++; OP[s, nc[s]] = op; VAL[s, nc[s]] = val }
    function term(s, t,   op, k, P, lo) {
      op = ""
      if (match(t, /^(>=|<=|>|<|=|\^|~>|~)/)) { op = substr(t, 1, RLENGTH); t = substr(t, RLENGTH + 1) }
      if (t == "") { bad = 1; return }
      k = parts(t, P); lo = num(P[1], P[2], P[3])
      if (k == 0) { if (op == "<" || op == ">") add(s, "<", 0); return }
      if (op == ">=") add(s, ">=", lo)
      else if (op == "<") add(s, "<", lo)
      else if (op == ">") add(s, ">=", after(P, k))
      else if (op == "<=") add(s, "<", after(P, k))
      else if (op == "^") {
        add(s, ">=", lo)
        add(s, "<", after(P, (P[1] > 0 || k == 1) ? 1 : (P[2] > 0 || k == 2) ? 2 : 3))
      }
      else if (op == "~" || op == "~>") { add(s, ">=", lo); add(s, "<", after(P, k == 1 ? 1 : 2)) }
      else { add(s, ">=", lo); add(s, "<", after(P, k)) }
    }
    BEGIN {
      r = ENVIRON["NVMF_RANGE"]
      if (r !~ /^[0-9a-zA-Z.*^~<>=| +-]*$/) exit 2
      gsub(/\|\|/, "|", r)
      sets = split(r, S, "|")
      if (sets == 0) { sets = 1; S[1] = "" }
      for (s = 1; s <= sets; s++) {
        x = S[s]
        # ">= 18" -> ">=18"
        while (match(x, /[<>=^~] +/)) x = substr(x, 1, RSTART) substr(x, RSTART + RLENGTH)
        k = split(x, T, " ")
        if (k == 3 && T[2] == "-") {
          parts(T[1], P); add(s, ">=", num(P[1], P[2], P[3]))
          m = parts(T[3], Q); if (m > 0) add(s, "<", after(Q, m))
        } else for (i = 1; i <= k; i++) term(s, T[i])
      }
      if (bad) exit 2
    }
    /^v?[0-9]+\.[0-9]+\.[0-9]+$/ {
      parts($0, P); v = num(P[1], P[2], P[3])
      for (s = 1; s <= sets; s++) {
        ok = 1
        for (i = 1; i <= nc[s]; i++) {
          if (OP[s, i] == ">=" && !(v >= VAL[s, i])) ok = 0
          if (OP[s, i] == "<" && !(v < VAL[s, i])) ok = 0
        }
        if (ok) { if (v >= top) { top = v; best = $0 }; break }
      }
    }
    END { if (!bad && best != "") print best }
  '
}

# Which installed version satisfies what a file says? Prints it, or nothing.
_nvmf_resolve() {
  local file="$1" value="$2" now found
  case "$file" in
    */package.json)
      now=$(nvm current 2>/dev/null)
      # Stay on the active version if it already fits.
      found=$(printf '%s\n' "$now" | _nvmf_best "$value")
      [ -n "$found" ] || found=$(command ls "$NVM_DIR/versions/node" 2>/dev/null | _nvmf_best "$value")
      ;;
    *)
      # A version or an nvm alias such as "lts/iron". Anything else is not passed to nvm.
      case "$value" in
        -* | *[!A-Za-z0-9._/*-]*) return 2 ;;
      esac
      found=$(nvm version "$value" 2>/dev/null)
      [ "$found" != N/A ] || found=
      ;;
  esac
  printf '%s' "$found"
}

_nvmf_say() { [ -n "${NVM_FOLLOW_QUIET:-}" ] || printf 'nvm-follow: %s\n' "$*" >&2; }

_nvmf_follow() {
  command -v nvm >/dev/null 2>&1 || return 0
  local hit file value key want now
  if hit=$(_nvmf_find); then
    file=${hit%%$'\t'*}
    value=${hit#*$'\t'}
  else
    file='' value=''
  fi
  key="$file|$value"
  [ "$key" != "${_NVMF_KEY:-}" ] || return 0
  _NVMF_KEY="$key"
  now=$(nvm current 2>/dev/null)

  if [ -z "$file" ]; then
    # Out of every project: go back, unless you picked another version yourself in the meantime.
    if [ -n "${_NVMF_BEFORE:-}" ] && [ "$now" = "${_NVMF_SET:-}" ] && [ "$_NVMF_BEFORE" != "$now" ]; then
      nvm use --silent "$_NVMF_BEFORE" >/dev/null 2>&1 && _nvmf_say "back to $_NVMF_BEFORE"
    fi
    _NVMF_BEFORE='' _NVMF_SET=''
    return 0
  fi

  if ! want=$(_nvmf_resolve "$file" "$value") || [ -z "$want" ]; then
    _nvmf_say "$file wants \"$value\", and no installed version matches. Try: nvm install <version>"
    return 0
  fi
  [ "$want" != "$now" ] || return 0
  if nvm use --silent "$want" >/dev/null 2>&1; then
    [ -n "${_NVMF_BEFORE:-}" ] || _NVMF_BEFORE="$now"
    _NVMF_SET=$(nvm current 2>/dev/null)
    _nvmf_say "Node $_NVMF_SET, because $file says \"$value\""
  else
    _nvmf_say "nvm could not switch to $want"
  fi
}

# "nvm-follow" says what it sees here; "nvm-follow now" applies it again.
nvm-follow() {
  local hit
  case "${1:-}" in
    now) _NVMF_KEY=''; _nvmf_follow ;;
    '')
      if hit=$(_nvmf_find); then printf '%s says "%s"\nactive: %s\n' "${hit%%$'\t'*}" "${hit#*$'\t'}" "$(nvm current 2>/dev/null)"
      else printf 'No .nvmrc, .node-version or engines.node from here up.\nactive: %s\n' "$(nvm current 2>/dev/null)"; fi
      ;;
    *) printf 'usage: nvm-follow [now]\n' >&2; return 2 ;;
  esac
}

if [ -n "${ZSH_VERSION:-}" ]; then
  autoload -Uz add-zsh-hook
  add-zsh-hook chpwd _nvmf_follow
  _nvmf_follow
elif [ -n "${BASH_VERSION:-}" ]; then
  _nvmf_prompt() {
    local status=$?
    if [ "$PWD" != "${_NVMF_PWD:-}" ]; then _NVMF_PWD="$PWD"; _nvmf_follow; fi
    return $status
  }
  case ";${PROMPT_COMMAND:-};" in
    *_nvmf_prompt*) ;;
    *) PROMPT_COMMAND="_nvmf_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
  esac
fi
