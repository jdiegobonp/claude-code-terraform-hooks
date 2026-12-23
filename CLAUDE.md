# Rules for the agent

- Always finish by running `make check`. Do not report work as done while it fails.
- Never invoke `tofu` or `terraform` directly. Use `make` targets (`make help` lists them).
- Never apply, destroy, import or change state. A human does that.
- Do not edit the controls: `.claude/`, `Makefile`, `.tflint.hcl`, `policy/`, `hooks-tests/`, `scripts/`.
- When a hook blocks or fails, explain its message to the user. Do not work around it.
