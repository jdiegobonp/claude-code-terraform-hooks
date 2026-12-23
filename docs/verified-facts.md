# Verified facts

Checked on 2026-12-22. Items that could not be confirmed are marked `TODO(verify)`.

## Claude Code hooks

| Fact | Source |
|---|---|
| Format: `hooks.<Event>[].{matcher, hooks[].{type, command, timeout, onFailure}}`; `timeout` in seconds, 600 by default | https://code.claude.com/docs/en/hooks |
| stdin has `session_id`, `cwd`, `hook_event_name`, `tool_name`, `tool_input`; Bash/Monitor use `tool_input.command` | https://code.claude.com/docs/en/hooks#pretooluse-input |
| `Write`, `Edit`, `Read` use `tool_input.file_path`, always absolute | https://code.claude.com/docs/en/hooks#pretooluse-input |
| Exit 0 success, exit 2 blocking (stderr is the reason), other codes non-blocking | https://code.claude.com/docs/en/hooks#exit-code-output |
| Exit 2: PreToolUse blocks the call, Stop forces continuation, PostToolUse only shows stderr, SessionStart does not block | https://code.claude.com/docs/en/hooks#exit-code-2-behavior-per-event |
| `onFailure: "block"` blocks on failure or timeout | https://code.claude.com/docs/en/hooks#block-the-action-when-a-hook-fails |
| Stop input has `stop_hook_active`; built-in cap of 8 consecutive continuations | https://code.claude.com/docs/en/hooks#stop-input |
| A `Bash` matcher on PreToolUse also runs for Monitor commands | https://code.claude.com/docs/en/hooks#match-monitor-commands |
| SessionStart plain stdout is added to context | https://code.claude.com/docs/en/hooks#exit-code-0 |
| Hooks of one event run in parallel | https://code.claude.com/docs/en/hooks |
| Edits to hooks in settings files are normally picked up without a restart | https://code.claude.com/docs/en/hooks |
| The tools reference lists no `MultiEdit` tool; it is kept in matchers as a harmless alias | https://code.claude.com/docs/en/tools-reference |

## Claude Code plugins

| Fact | Source |
|---|---|
| `.claude-plugin/plugin.json` requires only `name`; components live at the plugin root | https://code.claude.com/docs/en/plugins-reference |
| `hooks/hooks.json` wraps events in a top-level `hooks` key; quote `"${CLAUDE_PLUGIN_ROOT}"` | https://code.claude.com/docs/en/plugins-reference |
| `.claude-plugin/marketplace.json` requires `name`, `owner`, `plugins[].{name, source}` | https://code.claude.com/docs/en/plugin-marketplaces |

## AWS Emulator

| Fact | Source |
|---|---|
| Local emulator of AWS APIs, no AWS account needed; IAM policies are not evaluated like AWS | https://docs.aws.amazon.com/emulator/latest/userguide/what-is-service.html |
| No prebuilt image; build from the documented Dockerfile | https://docs.aws.amazon.com/emulator/latest/userguide/getting-started-docker.html |
| HTTPS on port 9297; `GET /__admin/health` returns `ok`; per-run credentials and CA under `~/.aws/emulator/<port>/`; `--telemetry off` | https://docs.aws.amazon.com/emulator/latest/userguide/cli-reference.html |
| SDK variables: `AWS_ENDPOINT_URL`, `AWS_SHARED_CREDENTIALS_FILE`, `AWS_CONFIG_FILE`, `AWS_CA_BUNDLE`, `AWS_EC2_METADATA_DISABLED`; unset real credential variables | https://docs.aws.amazon.com/emulator/latest/userguide/point-sdk-to-emulator.html |
| Linux `.deb` / `.rpm` packages for CI | https://docs.aws.amazon.com/emulator/latest/userguide/getting-started-linux.html |

## LocalStack

| Fact | Source |
|---|---|
| `LOCALSTACK_AUTH_TOKEN` is mandatory to start the container | https://docs.localstack.cloud/aws/getting-started/auth-token/ |
| Gateway port 4566, `/_localstack/health` | https://docs.localstack.cloud/aws/getting-started/installation/ |
| Dummy credentials `test` / `test` | https://docs.localstack.cloud/aws/integrations/infrastructure-as-code/terraform/ |
| Tag `2026.12.0` exists | https://hub.docker.com/r/localstack/localstack/tags |
| `TODO(verify)`: LocalStack was never started here (no token available) | - |

## Observed on this machine (2026-12-22)

| Observation | How |
|---|---|
| The apply test passes against AWS Emulator in Docker on macOS with `s3_use_path_style` and `AWS_CA_BUNDLE` | `make test-local` |
| The container is removed when a test fails | `make test-local` with a broken assertion |
| The native `.deb` package and `scripts/emulator-start.sh` work on Ubuntu 24.04, and the hook tests pass there | Linux container |
| LocalStack refuses to start without a valid license; the emulator tests were not run against it | `EMULATOR=localstack scripts/emulator-start.sh` |
