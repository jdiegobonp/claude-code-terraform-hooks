#!/usr/bin/env bash
# PreToolUse (Edit|Write|MultiEdit): generated and state files are never hand-edited.
set -euo pipefail

finished=0
# shellcheck disable=SC2329 # invoked by the trap
on_exit() {
  local rc=$?
  if [ "$finished" != 1 ]; then
    echo "[hook 02] internal error (status $rc); blocking to be safe." >&2
    exit 2
  fi
}
trap on_exit EXIT
block() {
  finished=1
  echo "[hook 02] $1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || block "jq is required by the guard hooks. Ask the user to install it."
path=$(jq -r '.tool_input.file_path // empty')

# Lower-case: the default macOS file system ignores case.
lower=$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')
name=${lower##*/}

case "/$lower" in
  */.terraform/*) block "$path is generated provider/module data. Regenerate it with 'make init'." ;;
esac
case "$name" in
  *.tfstate | *.tfstate.*) block "$path is Terraform state. Never edit it; ask the user if state needs repair." ;;
  tfplan*) block "$path is a saved plan. Regenerate it with 'make plan' instead of editing." ;;
  *.auto.tfvars | *.auto.tfvars.json) block "$path is loaded automatically into every plan. Ask the user to change it." ;;
  .terraform.lock.hcl) block "$path is the dependency lock file. Regenerate it with 'make init'." ;;
esac
finished=1
exit 0
