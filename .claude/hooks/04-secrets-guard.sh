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
in_aws_dir=0 seen_sensitive=0 fed_reader=0 may_name_secrets=0
tool=$(printf '%s' "$input" | jq -r '.tool_name // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

tfvars_has_secrets() {
  local file=$1
  case "$file" in /*) ;; *) file=${cwd:-.}/$file ;; esac
  [ -f "$file" ] || return 1
  grep -qiE '(password|passwd|secret|token|private_key|access_key|api_key)[A-Za-z0-9_"]*[[:space:]]*[=:]|AKIA[0-9A-Z]{16}' "$file"
}

# .env templates hold names, not values.
sensitive_name() { # path
  # Longer than any path: prose, and slow to trim in bash 3.2.
  [ ${#1} -le 4096 ] || return 1
  local name=${1##*/} found=1
  # File names are not case-sensitive on macOS.
  shopt -s nocasematch
  case "$name" in
    .env.example | .env.sample | .env.template | .env.dist) ;;
    .env* | *.pem) found=0 ;;
  esac
  shopt -u nocasematch
  return "$found"
}

check_path() {
  local path=$1 name=${1##*/}
  shopt -s nocasematch
  case "$path" in
    */.aws/credentials | .aws/credentials) block "AWS credentials must not be read. Use 'aws sts get-caller-identity' to see who you are." ;;
    /proc/*/environ) block "Dumping the process environment can expose secrets." ;;
  esac
  if [ "$in_aws_dir" = 1 ] && [ "$name" = credentials ]; then
    block "AWS credentials must not be read."
  fi
  case "$name" in
    *.pem) block "$path is key material and must not be read." ;;
    *.tfvars | *.tfvars.json)
      if tfvars_has_secrets "$path"; then
        block "$path looks like it holds secrets. Read variables.tf to learn the variable names."
      fi
      ;;
  esac
  if sensitive_name "$path"; then
    block "$path may hold secrets. Ask the user which variable names you need, not their values."
  fi
  shopt -u nocasematch
}

# shellcheck disable=SC2329 # called by shell-walk.sh
on_input() { check_path "$1"; }

# shellcheck disable=SC2329 # called by shell-walk.sh
on_command() {
  local cmd=$1 word skip_pattern=0 skip_next=0 negated=0
  shift
  # A sensitive name anywhere can be fed to a reader through xargs or find,
  # except one that find excludes (! -name, -not -name).
  if [ "$may_name_secrets" = 1 ]; then
    for word in "$@"; do
      if [ "$cmd" = find ]; then
        case "$word" in
          '!' | -not) negated=1; continue ;;
          -*) continue ;;
        esac
        if [ "$negated" = 1 ]; then negated=0; continue; fi
      fi
      if sensitive_name "$word"; then seen_sensitive=1; fi
    done
  fi

  case "$cmd" in
    printenv) block "printenv dumps environment values that may be secrets." ;;
    env) block "env with no command dumps the environment." ;;
    set) [ $# -gt 0 ] || block "set with no arguments dumps every shell variable." ; return 0 ;;
    export | declare | typeset)
      [ $# -gt 0 ] || block "$cmd would dump the environment."
      for word in "$@"; do case "$word" in -*) ;; *) return 0 ;; esac; done
      case "$*" in *p* | *x*) block "$cmd $* would dump the environment." ;; esac
      return 0
      ;;
    compgen)
      case " $* " in *" -e "* | *" -v "*) block "compgen $* lists the environment." ;; esac
      return 0
      ;;
    cd)
      case "${1:-}" in .aws | */.aws | .aws/ | */.aws/) in_aws_dir=1 ;; esac
      return 0
      ;;
    git)
      case "${1:-}" in
        show | cat-file) for word in "$@"; do case "$word" in *:*) check_path "${word#*:}" ;; esac; done ;;
      esac
      return 0
      ;;
    grep | egrep | fgrep | rg | sed | awk | jq) skip_pattern=1 ;;
    cat | bat | head | tail | less | more | base64 | xxd | od | strings | cut | sort | nl | tac | source | . | cp | diff) ;;
    *) return 0 ;;
  esac

  [ "$XARGS" = 0 ] || fed_reader=1
  # With -e/-f the pattern is given by the option, so every operand is a file.
  for word in "$@"; do
    case "$word" in -e* | -f* | --regexp* | --file*) [ "$skip_pattern" = 0 ] || skip_pattern=2 ;; esac
  done
  for word in "$@"; do
    if [ "$skip_next" = 1 ]; then
      skip_next=0
      continue
    fi
    case "$word" in
      -e | -f | --regexp | --file) [ "$skip_pattern" = 0 ] || skip_next=1; continue ;;
      -*) continue ;;
      '{}') fed_reader=1; continue ;;
    esac
    if [ "$skip_pattern" = 1 ]; then
      skip_pattern=0
      continue
    fi
    check_path "$word"
  done
}

# shellcheck source=/dev/null
. "$(dirname "$0")/lib/shell-walk.sh"

case "$tool" in
  Read) check_path "$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')" ;;
  *)
    command=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
    # Checking every argument is slow in bash; skip it when nothing could match.
    case "$(printf '%s' "$command" | tr -d "\"'\\\\" | tr '[:upper:]' '[:lower:]')" in
      *.env* | *.pem*) may_name_secrets=1 ;;
    esac
    walk "$command"
    if [ "$seen_sensitive" = 1 ] && [ "$fed_reader" = 1 ]; then
      block "A reader is being fed a file that may hold secrets."
    fi
    ;;
esac
allow
