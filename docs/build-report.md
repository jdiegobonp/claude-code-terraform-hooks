# Build report (2026-12-22)

## Built, by phase

| Phase | Result |
|---|---|
| 1 Scaffold | git, MIT license, verified facts, tooling report |
| 2 Contract | Makefile, `modules/s3-bucket`, tflint, Conftest policy |
| 3 Prevent | hooks 01-04 and the bash + jq test runner |
| 4 Verify and audit | hooks 05, 06, 10 |
| 5 Emulator | AWS Emulator and LocalStack scripts, hook 07, `make test-local` |
| 6 Plan | hook 08, plan fixtures, `make plan-check` |
| 7 Context | hook 09 |
| 8 Docs and CI | README, CLAUDE.md, hook map, workflow |
| 10 Plugin | `tf-guardrails` and marketplace (done before phase 9) |
| 9 Wiring | `.claude/settings.json`, last commit |

## Test results

- `make test-hooks`: 275 cases, 0 failures (macOS bash 3.2; Ubuntu 24.04 with mawk and gawk).
- `shellcheck` and `actionlint`: clean.
- `make check`: OK with OpenTofu, including the apply test on AWS Emulator. Verified with
  Terraform 1.14.8 during validation.
- `claude plugin validate --strict`: passed (warns that the plugin has no icon).
- Independent review by a second Claude Code session: four rounds; rounds 1-3 found gaps, all fixed;
  round 4 verdict OK.

## Not run

- The GitHub Actions workflow (first run is on the pull request).
- LocalStack end to end (no valid license).
- Installing the plugin from the marketplace.

## Tools

Missing at the start and installed with Homebrew: OpenTofu, conftest, shellcheck (plus actionlint).
Not installed: LocalStack CLI. See [tooling.md](tooling.md).

## TODO(verify)

- `docs/verified-facts.md`: LocalStack was never started successfully here.

## Assumptions not confirmed by documentation

- The `Edit` and `Write` inputs seen by PostToolUse match those of PreToolUse.
- `MultiEdit` is not in the current tools reference; keeping it in matchers is assumed harmless.
- LocalStack needs no setting beyond the ones in `scripts/emulator-start.sh`.

## Deviations from the request

- Hooks 09 and 10 never block by contract, so they have pass cases only, with output assertions.
- Phase 10 ran before phase 9: settings changes are picked up without restarting.
- Hooks 01 and 04 share a parser in `.claude/hooks/lib/` (awk and bash).
- Hook 01 also blocks `refresh` and `workspace delete`.
- AWS Emulator is the default emulator and the one used in CI, because LocalStack needs a token.
- Hook 04 allows `.env.example`, `.env.sample`, `.env.template` and `.env.dist`.

Known limits are listed in the [README](../README.md#limits).

## Publish

Add the article link to the README first. Then:

```bash
gh repo create claude-code-terraform-hooks --public --source=. --remote=origin
git push -u origin main
```
