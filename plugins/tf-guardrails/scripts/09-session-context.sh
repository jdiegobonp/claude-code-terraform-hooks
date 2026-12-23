#!/usr/bin/env bash
# SessionStart: stdout becomes context for the agent. Never blocks and never
# prints credentials. PROD_ACCOUNTS is a space-separated list of account IDs.
set -uo pipefail
trap 'exit 0' EXIT

root=${CLAUDE_PROJECT_DIR:-.}
tool=${TF:-tofu}
command -v "$tool" >/dev/null 2>&1 || tool=terraform
if command -v "$tool" >/dev/null 2>&1; then
  echo "IaC tool: $("$tool" version 2>/dev/null | head -n 1)"
else
  echo "IaC tool: neither tofu nor terraform is installed."
fi
echo "Always run make check before finishing. Use make targets instead of calling $tool directly."
echo
echo "Available targets:"
make -C "$root" --no-print-directory help 2>/dev/null || echo "  (no 'make help' target found)"

if [ -n "${PROD_ACCOUNTS:-}" ] && command -v aws >/dev/null 2>&1; then
  # macOS has no 'timeout'; the CLI's own limits keep this short.
  account=$(AWS_MAX_ATTEMPTS=1 aws sts get-caller-identity --query Account --output text \
    --cli-connect-timeout 3 --cli-read-timeout 3 2>/dev/null </dev/null)
  for prod in $PROD_ACCOUNTS; do
    if [ "$account" = "$prod" ]; then
      echo
      echo "!!! WARNING: the active AWS credentials belong to PRODUCTION account $account."
      echo "!!! Treat everything as READ-ONLY. Do not change any AWS resource."
    fi
  done
fi
exit 0
