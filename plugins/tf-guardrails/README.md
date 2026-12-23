# tf-guardrails

The hooks of [claude-code-terraform-hooks](../../README.md) as a Claude Code plugin.

```
/plugin marketplace add <path-or-owner/repo>
/plugin install tf-guardrails@claude-code-terraform-hooks
```

- Hooks 05, 06 and 09 call `make` in your repository. Copy the `Makefile`, `.tflint.hcl`, `policy/`
  and `scripts/` there too. Without a `make check` target, hook 06 blocks the first stop.
- `make test-local` and `make plan-check` run hooks 07 and 08 from `.claude/hooks/`, so copy those two
  files as well.
- Do not also wire the same hooks in `.claude/settings.json`, or they run twice.

The files in `scripts/` are copies made by `make package-plugin`; edit the sources in `.claude/hooks/`.
