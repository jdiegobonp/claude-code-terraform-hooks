#!/usr/bin/env bash
# PostToolUse (Edit|Write|MultiEdit): format and validate right after a Terraform
# edit. Kept fast on purpose: no lint, scan or tests here (see hook 06).
# The edit already happened; exit 2 only feeds the error back to the agent.
set -euo pipefail

command -v jq >/dev/null 2>&1 || { echo "[hook 05] jq not found; skipping validation." >&2; exit 2; }
path=$(jq -r '.tool_input.file_path // empty')
case "$path" in
  *.tf | *.tfvars | *.tftest.hcl) ;;
  *) exit 0 ;;
esac

root=${CLAUDE_PROJECT_DIR:-.}
for target in fmt validate; do
  if ! output=$(make -C "$root" --no-print-directory "$target" 2>&1); then
    echo "[hook 05] 'make $target' failed after editing $path. Fix it before continuing:" >&2
    printf '%s\n' "$output" | tail -n 30 >&2
    exit 2
  fi
done
exit 0
