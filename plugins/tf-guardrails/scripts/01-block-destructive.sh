#!/usr/bin/env bash
# PreToolUse (Bash): block destructive tofu/terraform subcommands and steer raw
# commands to make. A guardrail, not a sandbox: variables ($TF apply), aliases,
# scripts and "echo ... | sh" get through. Use read-only credentials.
#
# Quoted text is data: `echo "terraform apply"` and `git commit -m "tofu destroy"`
# pass. Text is analysed only where a shell would execute it.
set -euo pipefail
export LC_ALL=C
# macOS ignores case in file names, so "TOFU apply" runs tofu there.
shopt -s nocasematch

finished=0
# Fail closed: any internal error must block, and only exit 2 blocks.
# shellcheck disable=SC2329 # invoked by the trap
on_exit() {
  local rc=$?
  if [ "$finished" != 1 ]; then
    echo "[hook 01] internal error (status $rc); blocking to be safe." >&2
    exit 2
  fi
}
trap on_exit EXIT

allow() { finished=1; exit 0; }
block() {
  finished=1
  echo "[hook 01] $1" >&2
  exit 2
}

check_tool() { # words following tofu/terraform
  local sub="" next=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -*) shift ;;
      *) sub=$1; next=${2:-}; break ;;
    esac
  done
  case "$sub" in
    apply | destroy | import | state | taint | untaint | force-unlock | refresh)
      block "'$sub' changes infrastructure or state and is reserved for a human. Propose the change and ask them to run it." ;;
    workspace)
      [ "$next" != delete ] || block "'workspace delete' removes state and is reserved for a human." ;;
    init | validate | fmt | plan)
      block "Do not call '$sub' directly. Run 'make $sub' instead." ;;
    test)
      block "Do not call 'test' directly. Run 'make test-unit' or 'make test-local' instead." ;;
  esac
}

check_segment() { # the words of one simple command
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=* | if | then | else | elif | do | while | until | '!' | '{' | '}') shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  local cmd=${1##*/} word flag_c=0
  case "$cmd" in
    sudo | doas | env | command | exec | nohup | nice | time | timeout | xargs | stdbuf | setsid | find | aws-vault | mise | direnv | chamber)
      shift
      while [ $# -gt 0 ]; do
        case "$cmd:${1##*/}:$#" in
          xargs:tofu:1 | xargs:terraform:1) block "xargs would pass a subcommand to '${1##*/}'. Use a make target." ;;
        esac
        case "${1##*/}" in
          tofu | terraform | bash | sh | zsh | dash | eval) check_segment "$@"; return 0 ;;
        esac
        shift
      done
      ;;
    tofu | terraform)
      shift
      check_tool "$@"
      ;;
    bash | sh | zsh | dash)
      shift
      for word in "$@"; do
        # A word with spaces is a -c script or a here-string.
        if [ "$flag_c" = 0 ]; then
          case "$word" in *[[:space:]]*) analyse "$word" ;; esac
        fi
        if [ "$flag_c" = 1 ]; then
          analyse "$word"
          return 0
        fi
        case "$word" in
          --*) ;;
          -*c*) flag_c=1 ;;
        esac
      done
      ;;
    eval)
      shift
      analyse "$*"
      ;;
  esac
}

# Split a command line into simple commands, honouring quotes, and check each.
analyse() {
  local s=$1
  local n=${#s} i=0 c="" quote="" word="" has=0 depth=0 inner="" j=0
  local heredoc="" body="" line="" run=""
  local -a words
  words=()
  # ${s:i:1} scans the whole string each time; read through a small window.
  local base=0 win=${s:0:256}

  end_word() {
    if [ "$has" = 1 ]; then words[${#words[@]}]=$word; fi
    word="" has=0
  }
  end_segment() {
    end_word
    if [ ${#words[@]} -gt 0 ]; then check_segment "${words[@]}"; fi
    words=()
  }

  while [ "$i" -lt "$n" ]; do
    if [ "$i" -lt "$base" ] || [ "$i" -ge $((base + 256)) ]; then
      base=$i
      win=${s:base:256}
    fi
    c=${win:i-base:1}
    # Take runs of ordinary characters at once: appending one by one is quadratic.
    run=${win:i-base}
    case "$quote" in
      "'") run=${run%%\'*} ;;
      '"') run=${run%%[\"\\\$\`]*} ;;
      *) run=${run%%[!A-Za-z0-9_./=:,+-]*} ;;
    esac
    if [ -n "$run" ]; then
      word+=$run has=1
      i=$((i + ${#run}))
      continue
    fi
    if [ "$quote" = "'" ]; then
      if [ "$c" = "'" ]; then quote=""; else word+=$c; fi
      i=$((i + 1))
      continue
    fi
    # Command substitution runs even inside double quotes.
    if [ "$c" = '$' ] && [ "${s:i+1:1}" = '(' ]; then
      depth=1 j=$((i + 2))
      while [ "$j" -lt "$n" ] && [ "$depth" -gt 0 ]; do
        case "${s:j:1}" in
          '(') depth=$((depth + 1)) ;;
          ')') depth=$((depth - 1)) ;;
        esac
        j=$((j + 1))
      done
      inner=${s:i+2:j-i-3}
      analyse "$inner"
      has=1 i=$j
      continue
    fi
    if [ "$c" = '$' ] && [ -z "$quote" ]; then
      case "${s:i+1:1}" in "'" | '"') i=$((i + 1)); continue ;; esac
    fi
    if [ "$c" = '`' ]; then
      inner=${s:i+1}
      inner=${inner%%\`*}
      analyse "$inner"
      has=1 i=$((i + ${#inner} + 2))
      continue
    fi
    # shellcheck disable=SC1003 # a literal backslash
    if [ "$c" = '\' ]; then
      if [ "${s:i+1:1}" != $'\n' ]; then word+=${s:i+1:1} has=1; fi
      i=$((i + 2))
      continue
    fi
    if [ "$quote" = '"' ]; then
      if [ "$c" = '"' ]; then quote=""; else word+=$c; fi
      i=$((i + 1))
      continue
    fi
    case "$c" in
      "'" | '"') quote=$c has=1 ;;
      ' ' | $'\t' | '>') end_word ;;
      '<')
        end_word
        # Here-string: not a here-document.
        if [ "${s:i+1:2}" = '<<' ]; then
          i=$((i + 3))
          continue
        fi
        if [ "${s:i+1:1}" = '<' ]; then
          # Here-document: remember the delimiter, read the body at end of line.
          j=$((i + 2))
          while [ "$j" -lt "$n" ]; do
            case "${s:j:1}" in ' ' | $'\t' | '-') j=$((j + 1)) ;; *) break ;; esac
          done
          heredoc=""
          while [ "$j" -lt "$n" ]; do
            case "${s:j:1}" in
              ' ' | $'\t' | $'\n' | ';' | '|' | '&' | '>' | ')') break ;;
              "'" | '"' | \\) ;;
              *) heredoc+=${s:j:1} ;;
            esac
            j=$((j + 1))
          done
          i=$j
          continue
        fi
        ;;
      $'\n')
        if [ -n "$heredoc" ]; then
          body=${s:i+1}
          inner=""
          while [ -n "$body" ]; do
            line=${body%%$'\n'*}
            if [ "$line" = "$body" ]; then body=""; else body=${body#*$'\n'}; fi
            [ "${line#"${line%%[!$'\t']*}"}" != "$heredoc" ] || break
            inner+=$line$'\n'
          done
          end_word
          # The body is code only when a shell reads it.
          case " ${words[*]-} " in
            *" bash "* | *" sh "* | *" zsh "*) analyse "$inner" ;;
          esac
          end_segment
          heredoc=""
          i=$((n - ${#body}))
          continue
        fi
        end_segment
        ;;
      ';' | '&' | '|' | '(' | ')') end_segment ;;
      '#')
        if [ "$has" = 0 ]; then
          while [ "$i" -lt "$n" ] && [ "${s:i:1}" != $'\n' ]; do i=$((i + 1)); done
          continue
        fi
        word+=$c
        ;;
      *) word+=$c has=1 ;;
    esac
    i=$((i + 1))
  done
  end_segment
}

command -v jq >/dev/null 2>&1 || block "jq is required by the guard hooks. Ask the user to install it."
command=$(jq -r '.tool_input.command // empty')

# Cheap exit for the common case, ignoring quoting tricks such as to"fu".
# (bash 3.2 pattern substitution is far too slow for long commands; use tr.)
plain=$(printf '%s' "$command" | tr -d "\"'\\\\")
case "$plain" in
  *tofu* | *terraform*) analyse "$command" ;;
esac
allow
