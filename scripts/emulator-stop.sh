#!/usr/bin/env bash
# Stops whatever emulator-start.sh started and removes its files. Safe to repeat.
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)

if [ -f "$root/.emulator.pid" ]; then
  pid=$(cat "$root/.emulator.pid")
  # SIGTERM is a clean stop: the emulator deletes its credential files.
  kill "$pid" 2>/dev/null
  rm -f "$root/.emulator.pid"
fi
if command -v docker >/dev/null 2>&1; then
  for container in tf-guardrails-aws-emulator tf-guardrails-localstack; do
    if docker container inspect "$container" >/dev/null 2>&1; then
      docker stop "$container" >/dev/null && docker rm "$container" >/dev/null ||
        echo "WARNING: could not remove container $container" >&2
    fi
  done
fi
rm -f "$root/.emulator.env" "$root/.emulator.log"
exit 0
