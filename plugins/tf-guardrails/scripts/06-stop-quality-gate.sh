#!/usr/bin/env bash
# Stop: the agent may not finish while 'make check' fails.
# Loop guard: stop_hook_active is true when the agent is already continuing
# because of a Stop hook, so the gate forces one retry and then lets go.
set -euo pipefail

input=$(cat)
if command -v jq >/dev/null 2>&1; then
  active=$(printf '%s' "$input" | jq -r '.stop_hook_active // false')
else
  echo "[hook 06] jq not found; cannot run the quality gate safely." >&2
  exit 0
fi

root=${CLAUDE_PROJECT_DIR:-.}
if output=$(make -C "$root" --no-print-directory check 2>&1); then
  exit 0
fi

if [ "$active" = true ]; then
  message="[hook 06] WARNING: 'make check' still fails; allowing the stop to avoid a loop. Do not treat this work as done."
  echo "$message" >&2
  # Exit 0 hides stderr, so tell the user through the documented JSON field.
  jq -cn --arg m "$message" '{systemMessage: $m}'
  exit 0
fi

echo "[hook 06] 'make check' failed. Fix the cause (do not edit the controls) and finish again:" >&2
printf '%s\n' "$output" | tail -n 40 >&2
exit 2
