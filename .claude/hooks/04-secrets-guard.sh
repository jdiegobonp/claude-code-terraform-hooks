#!/usr/bin/env bash
# PreToolUse (Bash|Read): keep common secrets out of the agent's context.
#
# Pattern matching is not a security boundary: another interpreter, an encoded
# path or a copied file gets through. The real boundary is giving the agent
# read-only, short-lived IAM credentials and no access to production secrets.
set -euo pipefail
export LC_ALL=C

finished=0
# shellcheck disable=SC2329 # invoked by the trap
on_exit() {
  local rc=$?
  if [ "$finished" != 1 ]; then
    echo "[hook 04] internal error (status $rc); blocking to be safe." >&2
    exit 2
  fi
}
trap on_exit EXIT
allow() { finished=1; exit 0; }
block() {
  finished=1
  echo "[hook 04] $1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || block "jq is required by the guard hooks. Ask the user to install it."
input=$(cat)
tool=$(printf '%s' "$input" | jq -r '.tool_name // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

tfvars_has_secrets() {
  local file=$1
  case "$file" in /*) ;; *) file=${cwd:-.}/$file ;; esac
  [ -f "$file" ] || return 1
  grep -qiE '(password|passwd|secret|token|private_key|access_key|api_key)[A-Za-z0-9_"]*[[:space:]]*[=:]|AKIA[0-9A-Z]{16}' "$file"
}

check_path() {
  local path=$1 name lower
  lower=$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')
  name=${lower##*/}
  case "$lower" in
    */.aws/credentials | .aws/credentials) block "AWS credentials must not be read. Use 'aws sts get-caller-identity' to see who you are." ;;
    /proc/*/environ) block "Dumping the process environment can expose secrets." ;;
  esac
  case "$name" in
    .env*) block "$path may hold secrets. Ask the user which variable names you need, not their values." ;;
    *.pem) block "$path is key material and must not be read." ;;
    *.tfvars | *.tfvars.json)
      if tfvars_has_secrets "$path"; then
        block "$path looks like it holds secrets. Read variables.tf to learn the variable names."
      fi
      ;;
  esac
}

check_segment() {
  local skip_pattern=0 word
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=* | sudo | command | nohup | time) shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  local cmd=${1##*/}
  shift

  case "$cmd" in
    printenv) block "printenv dumps environment values that may be secrets." ;;
    env)
      while [ $# -gt 0 ]; do
        case "$1" in -* | *=*) shift ;; *) check_segment "$@"; return 0 ;; esac
      done
      block "env with no command dumps the environment." ;;
    set) [ $# -gt 0 ] || block "set with no arguments dumps every shell variable." ;;
    export | declare | typeset)
      if [ $# -eq 0 ] || [ "$1" = -p ] || [ "$1" = -x ]; then block "$cmd would dump the environment."; fi ;;
    grep | egrep | fgrep | rg | sed | awk) skip_pattern=1 ;;
    cat | head | tail | less | more | base64 | xxd | od | strings | cut | sort | nl | tac | source | . | cp | diff) ;;
    *)
      # Any command fed by input redirection still reads the file.
      while [ $# -gt 0 ]; do
        if [ "$1" = "<" ] && [ $# -gt 1 ]; then check_path "$2"; fi
        shift
      done
      return 0
      ;;
  esac

  for word in "$@"; do
    case "$word" in -* | "<") continue ;; esac
    if [ "$skip_pattern" = 1 ]; then
      skip_pattern=0
      continue
    fi
    check_path "$word"
  done
}

case "$tool" in
  Read) check_path "$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')" ;;
  *)
    command=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
    # bash 3.2 pattern substitution is far too slow for long commands.
    command=$(printf '%s' "$command" | tr -d "\"'\\\\" | sed 's/</ < /g')
    set -f
    while IFS= read -r segment || [ -n "$segment" ]; do
      read -r -a words <<<"$segment" || true
      [ ${#words[@]} -eq 0 ] || check_segment "${words[@]}"
    done <<<"$(printf '%s' "$command" | tr ';|&()`' '[\n*]')"
    ;;
esac
allow
