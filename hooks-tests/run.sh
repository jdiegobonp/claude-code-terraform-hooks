#!/usr/bin/env bash
# Pipes each cases/<hook>/{block,pass}-*.json into .claude/hooks/<hook>.sh.
# block-* must exit 2 with a reason on stderr; pass-* must exit 0.
#
# The optional "_test" key is removed before the hook sees the payload:
#   env {NAME: value}   args [..]   stdin_raw "..."   project "<fixtures dir>"
#   bin "<fixtures dir of stubs>"   stdout_contains/stdout_absent/stderr_contains/
#   log_contains/log_absent [..]    stderr_max_lines N
# "__PROJECT__" in a payload is replaced with the temporary project directory.
#
# Usage: run.sh [-v] [hook-name]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(dirname "$here")
verbose=0
if [ "${1:-}" = -v ]; then verbose=1; shift; fi
only=${1:-}

command -v jq >/dev/null 2>&1 || { echo "run.sh needs jq" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

total=0 failed=0

fail_case() { problems="$problems; $1"; }

run_case() {
  local hook=$1 file=$2 name expect rc=0 project="$tmp/project" problems="" value fixture
  name=$(basename "$file" .json)
  case "$name" in block-*) expect=2 ;; *) expect=0 ;; esac
  rm -rf "$project" && mkdir -p "$project"

  fixture=$(jq -r '._test.project // empty' "$file")
  [ -z "$fixture" ] || cp -R "$here/fixtures/$fixture/." "$project/"

  local -a env_args hook_args
  env_args=(-u CLAUDE_HOOK_ALLOW_CONTROL_EDITS -u PROD_ACCOUNTS -u AWS_ENDPOINT_URL
    -u AWS_ENDPOINT_URL_S3 -u AWS_ENDPOINT_URL_STS -u MAKEFLAGS -u MAKELEVEL -u MFLAGS
    "CLAUDE_PROJECT_DIR=$project" "STUB_LOG=$project/calls.log")
  fixture=$(jq -r '._test.bin // empty' "$file")
  [ -z "$fixture" ] || env_args+=("PATH=$here/fixtures/$fixture:$PATH")
  while IFS= read -r value; do
    [ -z "$value" ] || env_args+=("${value//__PROJECT__/$project}")
  done <<<"$(jq -r '._test.env // {} | to_entries[] | "\(.key)=\(.value)"' "$file")"
  hook_args=()
  while IFS= read -r value; do
    [ -z "$value" ] || hook_args+=("$repo/$value")
  done <<<"$(jq -r '._test.args // [] | .[]' "$file")"

  if jq -e '._test.stdin_raw != null' "$file" >/dev/null; then
    jq -r '._test.stdin_raw' "$file" >"$tmp/stdin"
  else
    jq -c 'del(._test)' "$file" | sed "s|__PROJECT__|$project|g" >"$tmp/stdin"
  fi

  (cd "$project" && env "${env_args[@]}" "$repo/.claude/hooks/$hook.sh" ${hook_args[@]+"${hook_args[@]}"}) \
    <"$tmp/stdin" >"$tmp/stdout" 2>"$tmp/stderr" || rc=$?

  [ "$rc" = "$expect" ] || fail_case "exit $rc, want $expect"
  if [ "$expect" = 2 ] && [ ! -s "$tmp/stderr" ]; then fail_case "empty stderr"; fi

  cat "$project"/.claude/audit/audit.jsonl >"$tmp/log" 2>/dev/null || : >"$tmp/log"
  local key target want
  for key in stdout_contains stdout_absent stderr_contains log_contains log_absent calls; do
    case "$key" in
      stdout_*) target=$tmp/stdout ;;
      stderr_*) target=$tmp/stderr ;;
      log_*) target=$tmp/log ;;
      calls) target=$project/calls.log ;;
    esac
    while IFS= read -r want; do
      [ -n "$want" ] || continue
      case "$key" in
        *_absent) ! grep -qF -- "$want" "$target" 2>/dev/null || fail_case "$key '$want'" ;;
        calls) [ "$(tr '\n' ' ' <"$target" 2>/dev/null)" = "$want " ] || fail_case "calls '$(tr '\n' ' ' <"$target" 2>/dev/null)', want '$want'" ;;
        *) grep -qF -- "$want" "$target" || fail_case "$key '$want' missing" ;;
      esac
    done <<<"$(jq -r --arg k "$key" '._test[$k] // [] | .[]' "$file")"
  done
  value=$(jq -r '._test.stderr_max_lines // empty' "$file")
  if [ -n "$value" ] && [ "$(wc -l <"$tmp/stderr")" -gt "$value" ]; then fail_case "stderr longer than $value lines"; fi

  total=$((total + 1))
  if [ -z "$problems" ]; then
    printf '  ok    %-26s %s\n' "$hook" "$name"
  else
    failed=$((failed + 1))
    printf '  FAIL  %-26s %s  (%s)\n' "$hook" "$name" "${problems#; }"
  fi
  if [ "$verbose" = 1 ]; then
    sed 's/^/          stdout| /' "$tmp/stdout"
    sed 's/^/          stderr| /' "$tmp/stderr"
    sed 's/^/          log   | /' "$tmp/log"
  fi
}

# Minimum coverage, so that deleting cases cannot turn the suite green.
# 09 and 10 never block by contract, so they need pass cases only.
check_coverage() {
  local hook=$1 blocks passes min_block=2 min_pass=2 min_total=4
  blocks=$(find "$here/cases/$hook" -name 'block-*.json' 2>/dev/null | wc -l)
  passes=$(find "$here/cases/$hook" -name 'pass-*.json' 2>/dev/null | wc -l)
  case "$hook" in
    01-* | 07-*) min_total=8 ;;
    09-* | 10-*) min_block=0 min_pass=4 ;;
  esac
  if [ "$blocks" -lt "$min_block" ] || [ "$passes" -lt "$min_pass" ] || [ $((blocks + passes)) -lt "$min_total" ]; then
    failed=$((failed + 1))
    printf '  FAIL  %-26s coverage: %d block / %d pass\n' "$hook" "$blocks" "$passes"
  fi
}

for script in "$repo"/.claude/hooks/*.sh; do
  hook=$(basename "$script" .sh)
  [ -z "$only" ] || [ "$only" = "$hook" ] || continue
  check_coverage "$hook"
  for file in "$here/cases/$hook"/block-*.json "$here/cases/$hook"/pass-*.json; do
    [ -e "$file" ] || continue
    run_case "$hook" "$file"
  done
done

echo
echo "hook tests: $total cases, $failed failures"
[ "$failed" = 0 ] && [ "$total" -gt 0 ]
