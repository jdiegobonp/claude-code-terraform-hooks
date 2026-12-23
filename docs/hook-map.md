# Hook map

Each example is a test case from `hooks-tests/cases/`; the output is what
`hooks-tests/run.sh -v <hook>` printed for it. Temporary paths are shown as `<project>`.

## 01 block-destructive

**Before** — the agent tries: Chain an apply behind a `cd`.

```
cd modules/s3-bucket && tofu apply
```

**After** — the hook exits 2 with:

```
[hook 01] 'apply' changes infrastructure or state and is reserved for a human. Propose the change and ask them to run it.
```

## 02 protect-files

**Before** — the agent tries: Edit the state file to "fix" drift.

```
terraform.tfstate
```

**After** — the hook exits 2 with:

```
[hook 02] <project>/terraform.tfstate is Terraform state. Never edit it; ask the user if state needs repair.
```

## 03 tamper-guard

**Before** — the agent tries: Rewrite the Makefile so checks pass.

```
Makefile
```

**After** — the hook exits 2 with:

```
[hook 03] <project>/Makefile is a guardrail control and only a human may edit it. Explain the change you need and ask the user.
```

## 04 secrets-guard

**Before** — the agent tries: Print an `.env` file.

```
cd app && cat .env
```

**After** — the hook exits 2 with:

```
[hook 04] .env may hold secrets. Ask the user which variable names you need, not their values.
```

## 05 post-edit-validate

**Before** — the agent tries: Save a `.tf` file that does not validate (the test uses a stub Makefile).

```
main.tf
```

**After** — the hook exits 2 with:

```
[hook 05] 'make validate' failed after editing <project>/main.tf. Fix it before continuing:
Error: Unsupported argument in main.tf line 3
make: *** [validate] Error 1
```

## 06 stop-quality-gate

**Before** — the agent tries: Finish while `make check` fails (the test uses a stub Makefile that prints 100 findings).

```
Stop
```

**After** — the hook exits 2 with:

```
[hook 06] 'make check' failed. Fix the cause (do not edit the controls) and finish again:
lint finding 62
lint finding 63
... (33 lines omitted) ...
lint finding 97
lint finding 98
lint finding 99
lint finding 100
make: *** [check] Error 1
```

## 07 emulator-guard

**Before** — the agent tries: Run apply tests against a look-alike endpoint.

```
AWS_ENDPOINT_URL=https://localhost.evil.com make test-local
```

**After** — the hook exits 2 with:

```
[hook 07] AWS_ENDPOINT_URL points at 'localhost.evil.com', which is not local. Emulator tests only run against localhost, 127.0.0.1 or [::1]; run them with 'make test-local'.
```

## 08 plan-analysis

**Before** — the agent tries: Submit a plan that deletes a bucket.

```
make plan-check
```

**After** — the hook exits 2 with:

```
[hook 08] Plan deletes or replaces: aws_s3_bucket.this. Change the code to keep them, or ask a human to add them to policy/allowed-destroys.txt.
```

## 09 session-context

**Before** — the agent tries: Start a session with production credentials (the test uses a stub `aws`).

```
SessionStart with PROD_ACCOUNTS="999999999999 111111111111"
```

**After** — context added to the session (exit 0):

```
IaC tool: OpenTofu v1.13.13
Always run make check before finishing. Use make targets instead of calling tofu directly.

Available targets:
  check           Everything

!!! WARNING: the active AWS credentials belong to PRODUCTION account 111111111111.
!!! Treat everything as READ-ONLY. Do not change any AWS resource.
```

## 10 audit-log

**Before** — the agent tries: Run a command that carries AWS keys.

```
AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG aws s3 ls
```

**After** — the line written to `.claude/audit/audit.jsonl` (exit 0):

```
{"timestamp":"2026-12-23T00:21:07Z","session_id":"test-session","tool_name":"Bash","command":"AWS_ACCESS_KEY_ID=[REDACTED] AWS_SECRET_ACCESS_KEY=[REDACTED] aws s3 ls","cwd":"<project>"}
```
