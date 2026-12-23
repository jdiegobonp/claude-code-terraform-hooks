# claude-code-terraform-hooks

Ten Claude Code hooks for AI-assisted Terraform and OpenTofu work: guardrails that do not depend on
the prompt. The agent proposes, deterministic code verifies, and a human approves what touches
production. Every hook is a shell script that calls no model, and the Makefile is the one contract
that you, the hooks and CI all run.

Companion code for the article: _link to be added_.

## Quick start

From a clone of this repository, with `TARGET` set to your Terraform or OpenTofu repository:

```bash
cp -R .claude Makefile .tflint.hcl policy scripts hooks-tests "$TARGET"/
cp .claude/settings.example.json "$TARGET"/.claude/settings.json
rm -rf "$TARGET"/.claude/audit
printf '%s\n' .terraform/ '*.tfstate' '*.tfstate.*' 'tfplan*' plan.json .emulator.env \
  .emulator.pid .emulator.log .claude/audit/ >>"$TARGET"/.gitignore
cd "$TARGET" && make test-hooks
```

Copy all of it: hooks 07 and 08 are run by the Makefile and use `scripts/` and `policy/`.
If `$TARGET` already has a `Makefile` or `.claude/settings.json`, merge them by hand.

The Makefile treats each directory under `modules/` as a module. Without `modules/`, the repository
root is the one module; set `MODULES="dir1 dir2"` for any other layout. `make docs-check` expects a
terraform-docs README per module:

```bash
terraform-docs markdown table --output-file README.md <module-dir>
```

Review `allowed_regions` and `mandatory_tags` in [policy/terraform.rego](policy/terraform.rego).

## Hook map

| # | Hook | Event | Matcher | What it prevents |
|---|---|---|---|---|
| 01 | [block-destructive](.claude/hooks/01-block-destructive.sh) | PreToolUse | `Bash` | apply, destroy and state commands; raw `tofu`/`terraform` instead of `make` |
| 02 | [protect-files](.claude/hooks/02-protect-files.sh) | PreToolUse | `Edit\|Write\|MultiEdit` | hand edits to state, plans, `.terraform/`, lock file, `*.auto.tfvars` |
| 03 | [tamper-guard](.claude/hooks/03-tamper-guard.sh) | PreToolUse | `Edit\|Write\|MultiEdit` | the agent editing its own guardrails |
| 04 | [secrets-guard](.claude/hooks/04-secrets-guard.sh) | PreToolUse | `Bash\|Read` | reading credentials, keys, `.env` files or dumping the environment |
| 05 | [post-edit-validate](.claude/hooks/05-post-edit-validate.sh) | PostToolUse | `Edit\|Write\|MultiEdit` | unformatted or invalid Terraform going unnoticed |
| 06 | [stop-quality-gate](.claude/hooks/06-stop-quality-gate.sh) | Stop | all | finishing while `make check` fails |
| 07 | [emulator-guard](.claude/hooks/07-emulator-guard.sh) | run by `make test-local` | - | apply tests against a non-local endpoint |
| 08 | [plan-analysis](.claude/hooks/08-plan-analysis.sh) | run by `make plan-check` | - | unapproved deletes and replacements |
| 09 | [session-context](.claude/hooks/09-session-context.sh) | SessionStart | all | starting without the rules, or unaware of a production account |
| 10 | [audit-log](.claude/hooks/10-audit-log.sh) | PostToolUse | `Bash\|Edit\|Write\|MultiEdit` | tool calls leaving no record |

Before and after examples: [docs/hook-map.md](docs/hook-map.md). Settings:
[.claude/settings.example.json](.claude/settings.example.json).

## Requirements

- Claude Code 2.1.314 or later (`onFailure`, and `Bash` matchers covering Monitor commands).
- bash 3.2+, awk, make, jq.
- For `make check`: OpenTofu 1.8+ (or Terraform 1.8+ with `TF=terraform`), tflint, trivy,
  conftest, terraform-docs.
- For `make test-local`: `curl`, and either Docker or an installed `aws-emulator`.
  `EMULATOR=localstack` needs Docker and `LOCALSTACK_AUTH_TOKEN`.
- Versions used to build this repository: [docs/tooling.md](docs/tooling.md).

The committed lock file is for OpenTofu. Running with `TF=terraform` rewrites
`.terraform.lock.hcl`; do not commit that change unless you switch tools.

## Emulator tests

`make test-local` starts [AWS Emulator](https://docs.aws.amazon.com/emulator/latest/userguide/what-is-service.html)
(default), checks that the endpoint is local, runs `tests/emulator/` and always stops it. The first
run builds the Docker image. `SKIP_EMULATOR=1` skips these tests with a warning.

## Maintaining the controls

Hook 03 stops the agent from editing the controls. To change them with Claude Code's help, start it
with the override in **your** shell:

```bash
CLAUDE_HOOK_ALLOW_CONTROL_EDITS=1 claude
```

Hooks inherit that environment; a command run by the agent cannot change it.

Addresses that may be deleted or replaced go in
[policy/allowed-destroys.txt](policy/allowed-destroys.txt), edited by a human.

## Limits

- **Hooks are not a security boundary.** They match patterns. Give the agent read-only, short-lived
  IAM credentials.
- Hook 01 does not follow shell variables (`$TF apply`), aliases, functions, script files, names
  built at run time (`$(printf to)fu`, numeric escapes such as `$'\x74ofu'`), wrappers it does not know, `make` overrides,
  `echo "tofu apply" | sh`, or containers running Terraform.
- Hook 03 only watches the file tools. A shell command (`sed -i`, `>`) can still change a control
  file, including `.claude/settings.json`. Review diffs of those paths.
- Hook 04 does not catch other interpreters, encoded paths, globs (`cat .en*`), `echo $SECRET`,
  copied files, variables, searching a whole directory (`grep -r SECRET .`) or the `Grep` tool.
  `.env.example`, `.env.sample`, `.env.template` and `.env.dist` are readable on purpose.
- Hooks 02 and 04 look at the path as written; a symlink with another name gets through hook 02.
- Hook 07 checks environment variables, not `endpoints` blocks inside a provider.
- Hook 06 forces one retry, then lets the agent stop with a warning.
- Hook 10 records successful calls only; blocked and failed calls are not logged.
  Redaction covers common forms only (AWS keys, `key=value`, `--token value`, `Authorization`,
  `-u user:password`, URLs); do not put secrets on the command line.
- **Emulator green is not AWS green.** AWS Emulator does not evaluate IAM policies like AWS does, and
  fidelity varies by service.
- The LocalStack path was not tested end to end; see [docs/verified-facts.md](docs/verified-facts.md).

## Plugin

The same hooks are packaged in [plugins/tf-guardrails](plugins/tf-guardrails). Hooks 05, 06 and 09
use the `Makefile` of the repository you work in, so copy it there first.

## License

[MIT](LICENSE)
