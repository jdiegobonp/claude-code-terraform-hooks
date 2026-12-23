#!/usr/bin/env bash
# PreToolUse (Bash): block destructive tofu/terraform subcommands and steer raw
# commands to make. A guardrail, not a sandbox: variables ($TF apply), aliases,
# scripts and "echo ... | sh" get through. Use read-only credentials.
#
# Quoted text is data: `echo "terraform apply"` and `git commit -m "tofu destroy"`
# pass. Text is analysed only where a shell would execute it.
set -euo pipefail
export LC_ALL=C
# The walker matches names case-insensitively, as macOS does.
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

# shellcheck disable=SC2329 # called by shell-walk.sh
check_tool() { # words following tofu/terraform
  local sub="" next=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -*) shift ;;
      *) sub=$1; next=${2:-}; break ;;
    esac
  done
  if [ "$XARGS" = 1 ]; then
    case "$sub" in
      "" | *'{}'*) block "xargs would supply the subcommand from its input. Use a make target." ;;
    esac
  fi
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

# shellcheck disable=SC2329 # called by shell-walk.sh
on_command() {
  case "$1" in
    tofu | terraform) shift; check_tool "$@" ;;
  esac
}
# shellcheck disable=SC2329 # called by shell-walk.sh
on_input() { :; }

# shellcheck source=/dev/null
. "$(dirname "$0")/lib/shell-walk.sh"

command -v jq >/dev/null 2>&1 || block "jq is required by the guard hooks. Ask the user to install it."
command=$(jq -r '.tool_input.command // empty')

# Cheap exit for the common case, ignoring quoting tricks such as to"fu".
# (bash 3.2 pattern substitution is far too slow for long commands; use tr.)
plain=$(printf '%s' "$command" | tr -d "\"'\\\\")
case "$plain" in
  *tofu* | *terraform*) walk "$command" ;;
esac
allow
