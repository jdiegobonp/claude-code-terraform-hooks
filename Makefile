# The single deterministic contract: humans, hooks and CI run these same targets.
SHELL := /bin/bash
.DEFAULT_GOAL := help
.NOTPARALLEL:

TF            ?= tofu
PLAN          ?= tfplan
PLAN_JSON     ?= plan.json
SKIP_EMULATOR ?= 0
EMULATOR      ?= aws-emulator

# Every directory under modules/; a repo without modules/ is treated as one root.
MODULES  ?= $(or $(patsubst %/,%,$(wildcard modules/*/)),.)
PLAN_DIR ?= $(firstword $(MODULES))

export EMULATOR

# $(call need,<command>,<how to fix>)
need = @command -v $(1) >/dev/null 2>&1 || { echo "ERROR: '$(1)' not found. $(2)" >&2; exit 1; }
# $(call each,<shell commands using $$d>)
each = @set -e; for d in $(MODULES); do $(1); done

CHECK_TARGETS := init fmt-check validate lint security policy test-unit test-local docs-check
ifneq ($(wildcard $(PLAN_JSON)),)
CHECK_TARGETS += plan-check
endif

.PHONY: help init fmt fmt-check validate lint security policy test-unit test-local \
        docs-check plan plan-check test-hooks check package-plugin

help: ## List targets
	@grep -hE '^[a-z][a-z-]*:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-15s %s\n", $$1, $$2}'

init: ## Initialise providers without a backend
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	$(call each,$(TF) -chdir=$$d init -backend=false -input=false >/dev/null)

fmt: ## Rewrite files to canonical format
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	@$(TF) fmt -recursive

fmt-check: ## Fail if any file is not formatted
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	@$(TF) fmt -check -diff -recursive || { echo "ERROR: run 'make fmt'." >&2; exit 1; }

validate: ## Validate every module (needs make init)
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	$(call each,$(TF) -chdir=$$d validate || { echo "ERROR: validate failed in $$d. If providers are missing run 'make init'." >&2; exit 1; })

lint: ## Run tflint
	$(call need,tflint,Install from https://github.com/terraform-linters/tflint)
	@tflint --init --config="$(CURDIR)/.tflint.hcl" >/dev/null
	$(call each,tflint --chdir=$$d --config="$(CURDIR)/.tflint.hcl")

security: ## Scan configuration with trivy
	$(call need,trivy,Install from https://trivy.dev)
	@trivy config --quiet --exit-code 1 --severity HIGH,CRITICAL --skip-dirs '**/.terraform' .

policy: ## Run Conftest rules and their unit tests
	$(call need,conftest,Install from https://www.conftest.dev)
	@conftest verify --policy policy
	$(call each,conftest test --policy policy --parser hcl2 $$d/*.tf)

test-unit: ## Plan-only tests with a mocked provider
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	$(call each,[ -d $$d/tests/unit ] || continue; $(TF) -chdir=$$d test -test-directory=tests/unit)

test-local: ## Apply tests against a local AWS emulator
ifeq ($(SKIP_EMULATOR),1)
	@echo "WARNING: SKIP_EMULATOR=1 - emulator tests were NOT run. This is not a full check." >&2
else
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	@set -e; \
	./scripts/emulator-start.sh; \
	trap './scripts/emulator-stop.sh' EXIT; \
	. ./.emulator.env; \
	./.claude/hooks/07-emulator-guard.sh </dev/null; \
	for d in $(MODULES); do \
	  [ -d $$d/tests/emulator ] || continue; \
	  $(TF) -chdir=$$d test -test-directory=tests/emulator; \
	done
endif

docs-check: ## Fail if a module README is out of date
	$(call need,terraform-docs,Install from https://terraform-docs.io)
	$(call each,terraform-docs markdown table --output-file README.md --output-check $$d >/dev/null || { echo "ERROR: run 'terraform-docs markdown table --output-file README.md $$d'." >&2; exit 1; })

plan: ## Save a plan of PLAN_DIR and export it as PLAN_JSON
	$(call need,$(TF),Install OpenTofu or run with TF=terraform.)
	@$(TF) -chdir=$(PLAN_DIR) plan -input=false -out=$(PLAN)
	@$(TF) -chdir=$(PLAN_DIR) show -json $(PLAN) > $(PLAN_JSON)

plan-check: ## Fail on unapproved deletes or policy violations in PLAN_JSON
	$(call need,jq,Install jq.)
	$(call need,conftest,Install from https://www.conftest.dev)
	@[ -f "$(PLAN_JSON)" ] || { echo "ERROR: $(PLAN_JSON) not found. Run 'make plan' first." >&2; exit 1; }
	@./.claude/hooks/08-plan-analysis.sh "$(PLAN_JSON)"
	@conftest test --policy policy --parser json "$(PLAN_JSON)"

test-hooks: ## Run the hook test cases
	$(call need,jq,Install jq.)
	@./hooks-tests/run.sh
	@[ ! -d plugins/tf-guardrails/scripts ] || diff -r .claude/hooks plugins/tf-guardrails/scripts >/dev/null || \
	  { echo "ERROR: plugin scripts are stale. Run 'make package-plugin'." >&2; exit 1; }

check: $(CHECK_TARGETS) ## Everything, cheapest first
	@echo "check: OK"

package-plugin: ## Copy the hook scripts into the plugin
	@mkdir -p plugins/tf-guardrails/scripts
	@rm -rf plugins/tf-guardrails/scripts && mkdir -p plugins/tf-guardrails/scripts
	@cp -R .claude/hooks/. plugins/tf-guardrails/scripts/
