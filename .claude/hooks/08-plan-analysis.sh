#!/usr/bin/env bash
# Called by 'make plan-check' (not wired to a Claude Code event).
# Usage: 08-plan-analysis.sh plan.json   (from: tofu show -json <planfile>)
# Fails when a resource would be deleted or replaced, unless its address is
# listed in policy/allowed-destroys.txt.
set -euo pipefail

block() {
  echo "[hook 08] $1" >&2
  exit 2
}

plan=${1:-}
[ -n "$plan" ] && [ -f "$plan" ] || block "Plan JSON '${plan:-<none>}' not found. Run 'make plan' first."
command -v jq >/dev/null 2>&1 || block "jq is required."

# Anything that is not a plan must fail rather than look like "no deletes".
deletes=$(jq -r '
  if (.format_version | type) != "string" then error("not a plan") else . end
  | (.resource_changes // [])[]
  | select(.change.actions | index("delete"))
  | .address
' "$plan" 2>/dev/null) || block "'$plan' is not a readable plan JSON. Regenerate it with 'make plan'."

root=${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}
allow_file=$root/policy/allowed-destroys.txt

denied=""
while IFS= read -r address; do
  [ -n "$address" ] || continue
  if [ -f "$allow_file" ] && grep -qxF -- "$address" <<<"$(grep -v '^[[:space:]]*#' "$allow_file")"; then
    continue
  fi
  denied="$denied $address"
done <<<"$deletes"

[ -z "$denied" ] || block "Plan deletes or replaces:$denied. Change the code to keep them, or ask a human to add them to policy/allowed-destroys.txt."
echo "plan analysis: no unapproved deletes."
