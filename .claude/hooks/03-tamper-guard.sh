#!/usr/bin/env bash
# PreToolUse (Edit|Write|MultiEdit): the agent may not edit its own guardrails.
# Limit: this covers the file tools only; shell redirections are not inspected.
#
# Human maintenance: start Claude Code with CLAUDE_HOOK_ALLOW_CONTROL_EDITS=1.
# Hooks inherit the environment of the Claude Code process, which the agent's
# shell commands cannot change.
set -euo pipefail

finished=0
# shellcheck disable=SC2329 # invoked by the trap
on_exit() {
  local rc=$?
  if [ "$finished" != 1 ]; then
    echo "[hook 03] internal error (status $rc); blocking to be safe." >&2
    exit 2
  fi
}
trap on_exit EXIT
allow() { finished=1; exit 0; }
block() {
  finished=1
  echo "[hook 03] $1" >&2
  exit 2
}

[ "${CLAUDE_HOOK_ALLOW_CONTROL_EDITS:-}" != 1 ] || allow
command -v jq >/dev/null 2>&1 || block "jq is required by the guard hooks. Ask the user to install it."

input=$(cat)
path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')
[ -n "$path" ] || allow
root=${CLAUDE_PROJECT_DIR:-$(printf '%s' "$input" | jq -r '.cwd // empty')}
root=$(cd -P "${root:-.}" && pwd -P)

# Canonical absolute path: collapse "." and "..", then resolve symlinks.
canonical() {
  local p=$1 part out="" rest="" hops=0 target
  case "$p" in /*) ;; *) p=$root/$p ;; esac
  while :; do
    out="" rest=${p#/}
    while [ -n "$rest" ]; do
      part=${rest%%/*}
      if [ "$part" = "$rest" ]; then rest=""; else rest=${rest#*/}; fi
      case "$part" in
        "" | .) ;;
        ..) out=${out%/*} ;;
        *) out=$out/$part ;;
      esac
    done
    [ -L "$out" ] && [ "$hops" -lt 10 ] || break
    target=$(readlink "$out")
    case "$target" in /*) p=$target ;; *) p=${out%/*}/$target ;; esac
    hops=$((hops + 1))
  done
  # Resolve symlinked parent directories using the deepest one that exists.
  local dir=$out tail=""
  while [ -n "$dir" ] && [ ! -d "$dir" ]; do
    tail=/${dir##*/}$tail
    dir=${dir%/*}
  done
  dir=$(cd -P "${dir:-/}" && pwd -P)
  printf '%s%s' "${dir%/}" "$tail"
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

full=$(lower "$(canonical "$path")")
rel=${full#"$(lower "$root")"/}

case "$rel" in
  .claude | .claude/* | makefile | gnumakefile | .tflint.hcl | policy | policy/* | hooks-tests | hooks-tests/* | scripts | scripts/*)
    block "$path is a guardrail control and only a human may edit it. Explain the change you need and ask the user." ;;
esac
allow
