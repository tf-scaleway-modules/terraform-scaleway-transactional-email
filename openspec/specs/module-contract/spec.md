# module-contract Specification

## Purpose
Tool and provider versions, inputs and outputs, defaults, no provider or backend configuration, what lands in state, checks, unknown-at-plan values, tests and documentation.

## Requirements

### Requirement: Supported tool and provider versions
The module SHALL declare `required_version = ">= 1.11.0"` and the provider `scaleway/scaleway` with `version = "~> 2.93"` in `versions.tf`. Both OpenTofu and Terraform SHALL accept the module at that floor; no OpenTofu-only construct is used.

#### Scenario: Older OpenTofu or Terraform
- **WHEN** the module is initialised with OpenTofu or Terraform older than 1.11.0
- **THEN** initialisation fails on the `required_version` constraint

#### Scenario: Provider constraint
- **WHEN** the module is initialised
- **THEN** the `scaleway/scaleway` provider is selected within `~> 2.93`

#### Scenario: Terraform consumer
- **WHEN** the module and each example under `examples/` are initialised with `terraform init -backend=false` and checked with `terraform validate`
- **THEN** validation succeeds, exactly as with OpenTofu

### Requirement: No provider or backend configuration
The module SHALL NOT contain a `provider` block, a `backend` block, a `local-exec` provisioner or any CLI call; the caller configures the Scaleway provider.

#### Scenario: Caller owns the provider
- **WHEN** a caller uses the module
- **THEN** the provider configuration comes from the caller and the module only declares `required_providers`

### Requirement: Inputs and defaults
The module SHALL expose exactly 10 inputs: `domain_name` and `accept_tos` (required, no default), and `project_id` (`null`), `region` (`null`), `tags` (`[]`), `dns` (`{ mode = "external" }`), `validation_timeout` (`null`), `webhooks` (`{}`), `blocked_emails` (`{}`), `sending_access` (`null`). Every variable SHALL have a `description` and a `type` (no `any`), and no input is a secret.

#### Scenario: Minimal input
- **WHEN** the caller sets only `domain_name = "mail.example.com"` and `accept_tos = true`
- **THEN** the plan contains one `scaleway_tem_domain` with `autoconfig = false`, no DNS record, no validation, no webhook, no blocked list entry and no IAM object

#### Scenario: Missing required input
- **WHEN** `domain_name` or `accept_tos` is not set
- **THEN** the plan fails because the variable has no default

### Requirement: Common inputs are validated
`project_id` SHALL be `null` or a UUID, `region` SHALL be `null` or `fr-par` (Transactional Email is only offered there), and `tags` SHALL be a list of `key=value` strings.

#### Scenario: Invalid project
- **WHEN** `project_id = "my-project"`
- **THEN** the plan is rejected with "project_id must be a UUID or null."

#### Scenario: Unsupported region
- **WHEN** `region = "nl-ams"`
- **THEN** the plan is rejected with "region must be null or fr-par (Transactional Email is only offered in fr-par)."

#### Scenario: Malformed tag
- **WHEN** `tags = ["purpose"]`
- **THEN** the plan is rejected with "tags must be a list of key=value strings."

### Requirement: Outputs
The module SHALL expose exactly 12 outputs, each with a `description`: `domain_id`, `domain_name`, `validated` (`null` without a validation resource), `dns_records` (map of `{ name, type, value, priority, ttl }`), `dns_record_ids`, `smtp` (host, ports, `auth_user`), `webhook_ids`, `blocked_list_ids`, `iam_application_id`, `iam_policy_id`, `iam_api_key_access_key` (`null` without `sending_access`) and `iam_api_key_secret_key` (sensitive, `null` unless the key has no `secret_id`).

#### Scenario: Outputs of a minimal domain
- **WHEN** the minimal configuration is applied on the mock provider
- **THEN** `domain_id` is the domain ID, `dns_records` has `spf`, `dkim` and `dmarc`, `dns_record_ids` is empty and the IAM outputs are `null`

### Requirement: What lands in state
The module SHALL NOT place a secret in state or plan except the IAM API key secret created without `secret_id` and with `allow_secret_in_state = true` (`DEVIATION(terraform-security)`). Public DNS values, the SMTP user (the project ID), SNS ARNs and blocked addresses are stored and documented in `SECURITY.md`.

#### Scenario: No secret by default
- **WHEN** any configuration without `sending_access.api_key` or with `api_key.secret_id` is planned
- **THEN** no sensitive value is in the plan and `iam_api_key_secret_key` is `null`

### Requirement: Warnings are checks
`checks.tf` SHALL hold the check blocks `domain_validated`, `dmarc_policy` and `api_key_expiry`; they warn and never block.

#### Scenario: Domain not validated
- **WHEN** the domain status is not `checked` (mock `status = "unchecked"`, applied)
- **THEN** check `domain_validated` warns that the SPF and DKIM records must be published and validated

#### Scenario: DMARC policy none
- **WHEN** the effective DMARC record contains `p=none` (`dns.dmarc_record = "v=DMARC1; p=none"` at plan time, or the value Scaleway writes in `autoconfig`, known after apply)
- **THEN** check `dmarc_policy` warns that the policy only monitors

#### Scenario: Enforcing DMARC
- **WHEN** `dns` leaves `dmarc_record` unset in `records` or `external` mode, or sets `p=quarantine`
- **THEN** check `dmarc_policy` does not warn

#### Scenario: API key without expiry
- **WHEN** `sending_access.api_key` is set without `expires_at`
- **THEN** check `api_key_expiry` warns that the key never expires

### Requirement: Offer subscription is a prerequisite
The module SHALL NOT manage the Transactional Email offer subscription (the provider has no resource for it) and SHALL NOT read it: a data source scoped to a check is reloaded at every plan and makes the second plan non-empty (found by the real run). The README SHALL state that the project needs a subscription before the domain can be created.

#### Scenario: Documented prerequisite
- **WHEN** a reader follows the README
- **THEN** it states that creating the domain fails with HTTP 403 without a subscription, how to subscribe to the free `essential` offer, its limits (1 webhook, no custom blocklist per domain) and that it cannot be cancelled

### Requirement: Values known only after apply
The module SHALL plan when `project_id`, `domain_name`, `dns.zone`, a webhook `sns_arn`, a blocked `email` or `sending_access.api_key.secret_id` come from resources of the caller (known only after apply): no `for_each` or condition is keyed on them.

#### Scenario: Unknown inputs
- **WHEN** those inputs are outputs of other resources and the plan runs
- **THEN** it succeeds and the records, webhook and blocked entry are planned

### Requirement: CI and integration entry points
CI SHALL run `tofu test` (job `validate-opentofu`, required by the release), `validate-examples` and `security-trivy`. `mise run test-integration` SHALL run `tests/integration/run.sh`; the `integration` workflow SHALL run its `owner` and `least` modes with the secrets of the GitHub environment `scaleway-sandbox`, never on pull requests, one run at a time, with the GitHub run ID as `RUN_SUFFIX`.

#### Scenario: CI secrets absent
- **WHEN** `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` or `SCW_DEFAULT_PROJECT_ID` is not set
- **THEN** the `integration` workflow prints `SKIPPED` and runs no test

#### Scenario: Least-privilege keys unset
- **WHEN** `SCW_ACCESS_KEY_LEAST` or `SCW_SECRET_KEY_LEAST` is unset
- **THEN** the `least` mode prints `SKIPPED` and does not fail

### Requirement: Empty second plan
After an apply of any supported configuration a second plan SHALL be empty: values are sent in the form the server reads back (regional domain ID, relative record names, `accept_tos = true`).

#### Scenario: Second plan after apply
- **WHEN** `tofu plan -detailed-exitcode` runs after the real-account apply of the fixture
- **THEN** it exits 0

### Requirement: Tests, examples and documentation
The repository SHALL have a mock-provider suite `tests/main.tftest.hcl` (a rejected-input run per validation, postcondition and check, outputs asserted), `examples/minimal` and `examples/complete` (provider block only in `examples/<name>/providers.tf`), an integration fixture `tests/integration` with `run.sh` (modes `owner`, `least`, `complete`), and a README (generated docs block, compatibility table, replacement caveats, what lands in state), `TESTING.md` and `SECURITY.md`.

#### Scenario: Suites pass
- **WHEN** `tofu test`, `tofu validate` (root, examples, fixture) and `pre-commit run -a` run
- **THEN** all pass and the README block is regenerated
