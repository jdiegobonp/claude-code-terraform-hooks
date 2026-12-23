#!/usr/bin/env bash
# Starts a local AWS emulator, waits until it is healthy and writes .emulator.env.
#   EMULATOR=aws-emulator (default) | localstack
# aws-emulator: uses the 'aws-emulator' binary if installed, otherwise Docker.
# localstack:   Docker; needs LOCALSTACK_AUTH_TOKEN.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
emulator=${EMULATOR:-aws-emulator}
env_file=$root/.emulator.env
pid_file=$root/.emulator.pid
log_file=$root/.emulator.log
container=tf-guardrails-$emulator

die() { echo "ERROR: $1" >&2; exit 1; }
need_docker() {
  command -v docker >/dev/null 2>&1 || die "Docker is required for EMULATOR=$emulator."
  docker info >/dev/null 2>&1 || die "The Docker daemon is not running. Start it and retry."
}

command -v curl >/dev/null 2>&1 || die "curl is required."
case "$emulator" in aws-emulator | localstack) ;; *) die "Unknown EMULATOR '$emulator'. Use aws-emulator or localstack." ;; esac
[ ! -e "$env_file" ] || die "$env_file exists: an emulator may be running. Run scripts/emulator-stop.sh first."

started=0
cleanup() {
  status=$?
  if [ "$status" -ne 0 ] && [ "$started" = 1 ]; then
    echo "--- emulator log ---" >&2
    if [ -f "$pid_file" ]; then tail -n 20 "$log_file" >&2; else docker logs --tail 20 "$container" >&2 || true; fi
    "$root/scripts/emulator-stop.sh" || true
  fi
}
trap cleanup EXIT

wait_healthy() { # url [curl options]
  local url=$1 i
  shift
  for i in $(seq 60); do
    if curl -sf --max-time 2 "$@" "$url" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  die "$emulator did not become healthy at $url after $i attempts."
}

# Lines shared by both emulators: nothing real may leak into the test run.
common_env() {
  cat <<ENV
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE AWS_DEFAULT_PROFILE
unset AWS_ENDPOINT_URL_S3 AWS_ENDPOINT_URL_STS AWS_ENDPOINT_URL_IAM AWS_IGNORE_CONFIGURED_ENDPOINT_URLS
export AWS_EC2_METADATA_DISABLED=true
export AWS_REGION=us-east-1
export AWS_DEFAULT_REGION=us-east-1
ENV
}

umask 077
case "$emulator" in
  aws-emulator)
    port=${EMULATOR_PORT:-9297}
    dir=$HOME/.aws/emulator/$port
    mkdir -p "$HOME/.aws/emulator"
    if command -v aws-emulator >/dev/null 2>&1; then
      nohup aws-emulator -p "$port" -t off >"$log_file" 2>&1 &
      echo $! >"$pid_file"
      started=1
    else
      need_docker
      echo "Building the AWS Emulator image (cached after the first run)..." >&2
      docker build -q -t tf-guardrails/aws-emulator -f "$root/scripts/aws-emulator.Dockerfile" "$root/scripts" >/dev/null
      user_args=()
      [ "$(uname -s)" != Linux ] || user_args=(--user "$(id -u):$(id -g)")
      docker run -d --name "$container" ${user_args[@]+"${user_args[@]}"} \
        --memory=2g --memory-swap=2g -p "127.0.0.1:$port:$port" \
        -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
        tf-guardrails/aws-emulator -p "$port" -t off >/dev/null
      started=1
    fi
    wait_healthy "https://127.0.0.1:$port/__admin/health" --cacert "$dir/ca.pem"
    {
      common_env
      cat <<ENV
export AWS_ENDPOINT_URL=https://127.0.0.1:$port
export AWS_SHARED_CREDENTIALS_FILE="$dir/emulator_credentials"
export AWS_CONFIG_FILE="$dir/config"
export AWS_CA_BUNDLE="$dir/ca.pem"
export AWS_DISABLE_HOST_PREFIX_INJECTION=true
ENV
    } >"$env_file"
    ;;
  localstack)
    [ -n "${LOCALSTACK_AUTH_TOKEN:-}" ] || die "LocalStack needs LOCALSTACK_AUTH_TOKEN. Export it, or use EMULATOR=aws-emulator."
    need_docker
    # -e NAME without a value keeps the token out of the process list.
    docker run -d --name "$container" -p 127.0.0.1:4566:4566 -e LOCALSTACK_AUTH_TOKEN \
      "localstack/localstack:${LOCALSTACK_VERSION:-2026.12.0}" >/dev/null
    started=1
    wait_healthy http://127.0.0.1:4566/_localstack/health
    {
      common_env
      cat <<ENV
export AWS_ENDPOINT_URL=http://127.0.0.1:4566
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_SHARED_CREDENTIALS_FILE=/dev/null
export AWS_CONFIG_FILE=/dev/null
ENV
    } >"$env_file"
    ;;
esac
echo "$emulator is ready. Environment written to .emulator.env" >&2
