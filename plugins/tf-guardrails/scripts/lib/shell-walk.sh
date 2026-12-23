# shellcheck shell=bash
# Sourced by hooks 01 and 04. walk "<command line>" finds every command a shell
# would run, looking through wrappers (sudo, timeout, xargs...), "bash -c",
# eval and here-documents, and calls:
#   on_command <name> [args...]     on_input <redirected-input-path>
# XARGS=1 while the command receives more arguments from xargs.
# Limits: variables, aliases, functions defined elsewhere and script files.

_walk_dir=${BASH_SOURCE[0]%/*}
XARGS=0
_line_shell=0
_here=""
# Options are case-sensitive (-e is not -E), so nocasematch stays off here.
set -f

walk() { # string
  local out rec type rest saved_ifs saved_shell=$_line_shell
  local -a words
  out=$(printf '%s' "$1" | awk -f "$_walk_dir/shell-split.awk")
  _line_shell=0
  while IFS= read -r -d $'\036' rec; do
    type=${rec%%$'\037'*}
    rest=${rec#*$'\037'}
    case "$type" in
      C)
        saved_ifs=$IFS
        IFS=$'\037'
        # shellcheck disable=SC2206 # splitting on the unit separator is intended
        words=($rest)
        IFS=$saved_ifs
        [ ${#words[@]} -eq 0 ] || _walk_cmd "${words[@]}"
        _here=""
        ;;
      I) on_input "$rest" ;;
      S) _here=$rest ;;
      H) [ "$_line_shell" = 0 ] || walk "$rest" ;;
      N) _line_shell=0 ;;
    esac
  done <<<"$out"
  _line_shell=$saved_shell
}

_walk_cmd() { # words of one simple command
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=* | if | then | else | elif | do | while | until | '!' | '{' | '}' | coproc) shift ;;
      function) shift; [ $# -eq 0 ] || shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  local cmd=${1##*/} takes="" skip=0
  shift
  case "$cmd" in *[[:upper:]]*) cmd=$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]') ;; esac

  case "$cmd" in
    sudo | doas) takes=" -u -g -p -C -h -U -r -t -D --user --group --prompt --close-from --host --other-user --role --type --chdir " ;;
    env) takes=" -u -C --unset --chdir " ;;
    nice) takes=" -n --adjustment " ;;
    timeout) takes=" -s -k --signal --kill-after " skip=1 ;;
    stdbuf) takes=" -i -o -e --input --output --error " ;;
    time) takes=" -o -f --output --format " ;;
    flock) takes=" -w -E --timeout --conflict-exit-code " skip=1 ;;
    script) takes=" -t " skip=1 ;;
    watch) takes=" -n --interval " ;;
    caffeinate) takes=" -t -w " ;;
    ionice) takes=" -c -n -p --class --classdata --pid " ;;
    xargs) takes=" -I -n -L -P -s -E -d -a -J -R --max-args --max-lines --max-procs --max-chars --arg-file --delimiter " ;;
    exec) takes=" -a " ;;
    nohup | setsid | builtin | arch) ;;
    command)
      case "${1:-}" in -v | -V) return 0 ;; esac
      ;;
    bash | sh | zsh | dash | ksh)
      _walk_shell "$@"
      return 0
      ;;
    eval)
      walk "$*"
      return 0
      ;;
    trap)
      while [ $# -gt 0 ]; do case "$1" in -*) shift ;; *) walk "$1"; return 0 ;; esac; done
      return 0
      ;;
    su)
      while [ $# -gt 1 ]; do case "$1" in -c) walk "$2"; return 0 ;; esac; shift; done
      return 0
      ;;
    ssh)
      while [ $# -gt 0 ]; do
        case "$1" in -i | -p | -o | -l | -L | -R | -F | -J) shift 2 || shift ;; -*) shift ;; *) break ;; esac
      done
      [ $# -le 1 ] || { shift; walk "$*"; }
      return 0
      ;;
    find)
      on_command find "$@"
      _walk_find "$@"
      return 0
      ;;
    aws-vault | chamber | mise | direnv | asdf)
      while [ $# -gt 0 ]; do
        case "${1##*/}" in
          --) shift; break ;;
          tofu | terraform | bash | sh | zsh) break ;;
        esac
        shift
      done
      [ $# -eq 0 ] || _walk_cmd "$@"
      return 0
      ;;
    *)
      on_command "$cmd" "$@"
      return 0
      ;;
  esac

  # A wrapper: skip its options to reach the command it runs.
  while [ $# -gt 0 ]; do
    case "$1" in
      --) shift; break ;;
      -S) if [ "$cmd" = env ] && [ $# -gt 1 ]; then walk "$2"; return 0; fi; shift ;;
      --*)
        case "$takes" in *" $1 "*) shift ;; esac
        [ $# -eq 0 ] || shift
        ;;
      -*)
        if _option_needs_next "$1" "$takes"; then shift; fi
        [ $# -eq 0 ] || shift
        ;;
      [A-Za-z_]*=*) shift ;;
      *) break ;;
    esac
  done
  if [ "$skip" = 1 ] && [ $# -gt 0 ]; then shift; fi
  if [ $# -eq 0 ]; then
    [ "$cmd" != env ] || on_command env
    return 0
  fi
  case "$cmd" in
    watch) case "$1" in *[[:space:]]*) walk "$*"; return 0 ;; esac ;;
    xargs)
      local before=$XARGS
      XARGS=1
      _walk_cmd "$@"
      XARGS=$before
      return 0
      ;;
  esac
  _walk_cmd "$@"
}

# In a group such as -Eu, the first letter that takes a value consumes the rest
# of the word; only when it is last does the value come from the next word.
_option_needs_next() { # -abc "takes list"
  local letters=${1#-}
  while [ -n "$letters" ]; do
    case "$2" in
      *" -${letters:0:1} "*) [ ${#letters} -eq 1 ]; return ;;
    esac
    letters=${letters:1}
  done
  return 1
}

_walk_shell() { # arguments of bash/sh/zsh
  local flag=0 stdin=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --) shift; break ;;
      --rcfile | --init-file) shift ;;
      --*) ;;
      [-+]*)
        case "$1" in -*c*) flag=1 ;; esac
        case "$1" in -*s*) stdin=1 ;; esac
        # -o and -O (also grouped, as in -euo) take a name.
        case "$1" in *[oO]*) shift ;; esac
        ;;
      *) break ;;
    esac
    [ $# -eq 0 ] || shift
  done
  if [ "$flag" = 1 ]; then
    [ $# -eq 0 ] || walk "$1"
  elif [ $# -eq 0 ] || [ "$stdin" = 1 ]; then
    # Reads its script from stdin: a here-string or here-document is code.
    _line_shell=1
    [ -z "$_here" ] || walk "$_here"
  fi
}

_walk_find() { # arguments of find: walk each -exec command
  local -a sub
  while [ $# -gt 0 ]; do
    case "$1" in
      -exec | -execdir | -ok)
        shift
        sub=()
        while [ $# -gt 0 ]; do
          case "$1" in ';' | '+') break ;; esac
          sub[${#sub[@]}]=$1
          shift
        done
        [ ${#sub[@]} -eq 0 ] || _walk_cmd "${sub[@]}"
        ;;
    esac
    [ $# -eq 0 ] || shift
  done
}
