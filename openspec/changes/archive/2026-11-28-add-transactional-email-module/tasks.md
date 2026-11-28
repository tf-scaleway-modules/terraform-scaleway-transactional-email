# Tasks

Standards: `terraform-versioning`, `terraform-providers`, `terraform-variables`, `terraform-outputs`, `terraform-security`, `terraform-testing`, `terraform-code-style`, `terraform-module-structure`, `quality-*`. Fetch `terraform-code-style`, `terraform-variables` and `terraform-outputs` before editing HCL. Commands run through `mise exec --`. Phase B (apply) stops before any real apply; group 7 (real account) needs the user's go-ahead; DNS only under `tfmod-it.leminnov.net` in the `leminnov.net` zone.

## 1. Scaffold and provider floor

- [x] 1.1 `versions.tf` (`required_version >= 1.11.0`, `scaleway/scaleway ~> 2.93`), skeleton `variables.tf`, lock file kept out of the repo tree before docs generation. Verify `tofu init -backend=false && tofu validate` and the same with `terraform`.

## 2. Domain, validation, DNS

- [x] 2.1 `variables.tf`: `project_id`, `region`, `tags`, `domain_name`, `accept_tos`, `dns`, `validation_timeout` with every validation of the `module-contract`, `domain` and `dns-records` specs (messages verbatim); `locals.tf`: effective validation timeout, relative record names, effective DMARC value, record set; `main.tf`: `scaleway_tem_domain.this`, `scaleway_tem_domain_validation.this` (`for_each` 0/1, `depends_on` records, postcondition `self.validated`); `dns.tf`: `scaleway_domain_record.this` (`for_each` over the set). Verify `tofu validate` and `tflint --recursive`.
- [x] 2.2 `outputs.tf`: `domain_id`, `domain_name`, `validated`, `dns_records`, `dns_record_ids`, `smtp`. Verify `tofu validate`.
- [x] 2.3 Tests (`mock_provider "scaleway"`): minimal plan; each DNS mode (autoconfig flag, records with relative names, domain equal to zone, MX opt-in, DMARC override); `expect_failures` for every validation (region, project_id, tags, domain_name, accept_tos, mode, zone/mode, domain outside zone, ttl, mx/dmarc with autoconfig, dmarc format, validation_timeout range and with external) and the postcondition (override validation `validated = false`, `command = apply`); outputs asserted. Verify `tofu test`.

## 3. Webhooks and blocked list

- [x] 3.1 `variables.tf`: `webhooks`, `blocked_emails` with validations; `main.tf`: `scaleway_tem_webhook.this`, `scaleway_tem_blocked_list.this`; `outputs.tf`: `webhook_ids`, `blocked_list_ids`. Verify `tofu validate`.
- [x] 3.2 Tests: a webhook and a blocked entry plan; `expect_failures` for key, event types (empty, unknown), ARN/name length, email, type. Verify `tofu test`.

## 4. Sending access

- [x] 4.1 `variables.tf`: `sending_access` with the validations of the `access` spec; `main.tf`: `scaleway_iam_application.this`, `scaleway_iam_policy.this`, `scaleway_iam_api_key.this` (`# DEVIATION(terraform-security)` comment on the in-state path); `outputs.tf`: four IAM outputs. Verify `tofu validate`.
- [x] 4.2 Tests: off, default identity, both protocols, key with `secret_id` (secret output `null`), key with the opt-in; `expect_failures` for project required, protocols, name, `secret_id`, `expires_at`, key without opt-in. Verify `tofu test`.

## 5. Checks

- [x] 5.1 `checks.tf`: `domain_validated`, `dmarc_policy`, `api_key_expiry`. Tests: a run per check with `expect_failures = [check.<name>]` (the first two with `command = apply` and `override_resource`, since status and DMARC value are unknown at plan; `dmarc_policy` also at plan with an explicit `p=none` override), clean configurations that raise none. Verify `tofu test`.

## 6. Examples, integration fixture, CI, docs

- [x] 6.1 `examples/minimal` (external DNS, outputs the records) and `examples/complete` (`records` mode in a zone from a variable, DMARC `quarantine`, a webhook to a topic ARN variable, a blocked entry, `sending_access` with a Secret Manager secret; names with prefix `tfmod-transactional-email-it`, tags `purpose=module-test`, `accept_tos` explicit); each with `versions.tf`, `providers.tf` (the only provider blocks), `main.tf`, `outputs.tf`. Verify `tofu`/`terraform` `init -backend=false && validate` in both and `grep -rn 'provider "scaleway"'` lists only `providers.tf` files.
- [x] 6.2 `tests/integration/` (`main.tf`, `providers.tf`, `variables.tf`, `versions.tf`, `outputs.tf`, `run.sh` with `MODE=owner|least|complete`, `set -euo pipefail; set +x`, traps `EXIT`/`INT`/`TERM`, suffix `tfmod-transactional-email-it-<CI_PIPELINE_ID|epoch>`, domain `<suffix>.tem.tfmod-it.leminnov.net`, plan -> apply -> server-side assertions with `scw` JSON (domain, records, validation) -> secret checks with a random sentinel (plan JSON, every member of the unzipped plan, `tofu state pull`, logs, `grep -qF -f`, positive control first) -> `plan -detailed-exitcode` == 0 -> destroy (output captured, filtered on failure; kept state only) -> leftover listing filtered on this run, LIST only). Verify `bash -n`, `shellcheck`, `shfmt` through `pre-commit run -a`, `tofu init -backend=false && tofu validate` in the fixture.
- [x] 6.3 `mise.toml` kept identical to the family kit (tasks `test`, `scan`, `test-integration`; `test-examples` only if `MODE=complete` needs it); `.gitlab/integration.yml` timeout only. Verify `mise tasks` and `mise run scan`.
- [x] 6.4 `README.md` structured like `scaleway-redis` (exact header and footer, no GitLab mention, usage `?ref=v1.0.0`, DNS modes with the three examples, validation and replacement caveats, SPF merge note, what lands in state, sending identity and SMTP settings, compatibility table with applied suites/provider/OpenTofu/Terraform/date left to the real run, terraform-docs block); verify `pre-commit run -a` regenerates it with `~> 2.93`. `TESTING.md` and `SECURITY.md` already written for this module; keep them in step with the final behaviour.

## 6b. Review adoptions (paladin)

- [x] 6b.0 Regression test (`tests/unknown` helper module + run `plans_with_values_unknown_until_apply`): values known only after apply (secret_id, project_id, dns.zone, domain_name, sns_arn, blocked email) must not break the plan; verified to fail without the `locals.tf` fix (`api_key` compared to null) and pass with it.

- [x] 6b.1 B2/apex: `dns.dmarc_record` default `v=DMARC1; p=quarantine` (records, external), `dns.allow_apex`; unit tests (default, custom, explicit `p=none` warns, apex refused/allowed, flag outside records).
- [x] 6b.2 P1 guard in `run.sh` before every apply (fixture and complete); P2 real-key needle; P4/P6 README and descriptions (domain_name/project_id revoke the domain and stop sending; destroy leaves external DNS dangling); P5 no recipient.

## 7. Verify (no real account)

- [x] 7.1 `tofu fmt -check -recursive`, `tofu` and `terraform` `init -backend=false && validate` (root, examples, fixture), `tflint --init && tflint --recursive`, `tofu test`, `mise run scan`, `bash -n` and `shellcheck`, `pre-commit run -a` twice (`git add -N .` first, `git reset -q` after), `mise run spec-validate`: all pass, output reported as-is.

## 8. Real-account test (approved only when told; fr-par, smallest, no email sent)

- [x] 8.1 `mise run test-integration` owner: domain `<suffix>.tem.tfmod-it.leminnov.net`, `records` mode in zone `leminnov.net` (only names under `tfmod-it.leminnov.net`), validation wait <= 10 min, `scw tem domain get` and `scw dns record list` assertions, no email sent, empty second plan, destroy (domain revoked, records removed), leftover listing (TEM domains, DNS records, IAM applications, secrets) empty for this run. No autoconfig trial (review): autoconfig is unit-tested and documented as unverified. Cost: 0 (free `essential` offer, prerequisite subscription made once by hand: it cannot be cancelled; no email), about 10-15 minutes. `least` prints `SKIPPED` without the `_LEAST` keys.
- [x] 8.2 `examples/complete` and `MODE=complete`: DNS guard, apply -> empty second plan -> destroy; sending identity key secret in Secret Manager, the real key secret (0600 file, positive control by SMTP AUTH without sending) in no plan artifact, state, output or log; a secret version is billed monthly (cents), deleted by the run. Fill the README compatibility table (provider 2.93.0, OpenTofu 1.13.10, date).

## 9. Release

- [ ] 9.1 Commit subject reads as the CHANGELOG line (git-cliff generates the file; `mise run changelog` at release), message body notes the initial release v1.0.0; archive the change with `openspec-archive-change` (fix the TBD Purpose of each main spec); leave everything unstaged for the orchestrator.
