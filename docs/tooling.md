# Tooling

Versions used to build and test this repository (macOS, 2026-12-22).

| Tool | Version | Note |
|---|---|---|
| bash | 3.2.57 | macOS system bash; scripts must stay 3.2 compatible |
| GNU make | 3.81 | |
| OpenTofu | 1.13.13 | default `TF` |
| Terraform | 1.14.8 | alternative `TF`, installed with tfenv. A second Homebrew 1.5.7 on the same machine is too old: the module needs 1.8+ |
| jq | 1.7.1 | |
| tflint | 0.61.0 | |
| trivy | 0.69.3 | |
| conftest | 0.71.1 | |
| terraform-docs | 0.22.0 | |
| shellcheck | 0.12.0 | |
| Docker | 29.2.0 | |
| Claude Code | 2.1.356 | `onFailure` needs 2.1.295+, Bash matcher on Monitor needs 2.1.314+ |

Not installed: LocalStack (needs `LOCALSTACK_AUTH_TOKEN`).
