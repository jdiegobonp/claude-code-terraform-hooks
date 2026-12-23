#!/usr/bin/env bash
# Called by 'make test-local' (not wired to a Claude Code event): refuse to run
# apply-based tests unless every configured AWS endpoint is on loopback.
# Reads only the environment; stdin is ignored.
set -euo pipefail
export LC_ALL=C

block() {
  echo "[hook 07] $1 Emulator tests only run against localhost, 127.0.0.1 or [::1]; run them with 'make test-local'." >&2
  exit 2
}

check_endpoint() { # variable-name value
  local name=$1 url=$2 authority host port=""
  case "$url" in
    http://* | https://*) ;;
    *) block "$name is '$url', not an http(s) URL." ;;
  esac
  authority=${url#*://}
  authority=${authority%%[/?#]*}
  case "$authority" in
    *@* | *\\*) block "$name contains user info or a backslash." ;;
    \[*\]*) host=${authority%%]*}] port=${authority#*]} ;;
    *:*) host=${authority%%:*} port=:${authority#*:} ;;
    *) host=$authority ;;
  esac
  [[ $port =~ ^(:[0-9]+)?$ ]] || block "$name has a malformed port in '$url'."
  case "$(printf '%s' "$host" | tr '[:upper:]' '[:lower:]')" in
    localhost | 127.0.0.1 | '[::1]') ;;
    *) block "$name points at '$host', which is not local." ;;
  esac
}

case "$(printf '%s' "${AWS_IGNORE_CONFIGURED_ENDPOINT_URLS:-}" | tr '[:upper:]' '[:lower:]')" in
  true) block "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS=true would send requests to real AWS." ;;
esac
[ -n "${AWS_ENDPOINT_URL:-}" ] || block "AWS_ENDPOINT_URL is empty, so requests would go to real AWS."
check_endpoint AWS_ENDPOINT_URL "$AWS_ENDPOINT_URL"
# Service-specific variables override AWS_ENDPOINT_URL, so check them too.
for name in $(compgen -e | grep '^AWS_ENDPOINT_URL_' || true); do
  [ -z "${!name}" ] || check_endpoint "$name" "${!name}"
done
exit 0
