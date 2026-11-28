# Proposal

## Why

Teams that send mail through Scaleway Transactional Email (TEM) repeat the same hand-written blocks: a
`scaleway_tem_domain`, DNS records copied by hand from the console, a validation that nobody waits for, a DMARC record
left out, and project-wide API keys pasted into applications. This repository holds only the GitLab "Initial commit";
there is no module yet. The module gives one reviewed way to onboard a sending domain with a clear DNS contract (Scaleway
autoconfig, records created in a Scaleway zone, or records exposed for an external DNS), a bounded validation, optional
webhooks and blocked list entries, and an optional least-privilege sending identity whose secret stays out of state.
Provider 2.93.0 (2026-11-20) is current.

## What Changes

Initial release, **semver major v1.0.0** (`terraform-versioning`: first tag of the module, no previous contract).
Everything below is new; nothing is removed or renamed.

- **Domain**: `scaleway_tem_domain.this` for `domain_name` with an explicit `accept_tos` (must be `true`); `autoconfig`
  is derived from `dns.mode`. The domain, its project and `accept_tos` are ForceNew; destroy revokes the domain.
- **DNS contract** (`dns` input, default `{ mode = "external" }`, the module writes no DNS by default): `autoconfig`
  (Scaleway writes SPF, DKIM, DMARC, MX in its own zone), `records` (the module creates `scaleway_domain_record` SPF, DKIM,
  DMARC and, opt-in, MX in `dns.zone`) or `external` (nothing created; the output `dns_records` lists what to publish).
  DMARC is always part of the set and enforcing by default (`p=quarantine` in `records` and `external`; `p=none` only as an explicit `dns.dmarc_record`, flagged by a check). In `records` mode the apex of the zone needs `dns.allow_apex = true`. Autoconfig is unit-tested only (not exercised on a real zone).
- **Validation**: `scaleway_tem_domain_validation.this` waits for the domain (bounded by `validation_timeout`, default 300 s
  when the module or Scaleway controls the DNS, no wait with external DNS) and a postcondition asserts `validated`.
- **Webhooks and blocked list** (optional maps): `scaleway_tem_webhook.this` to an SNS topic ARN, `scaleway_tem_blocked_list.this`.
- **Optional sending identity** (`sending_access`, off by default): `scaleway_iam_application`, a `scaleway_iam_policy`
  limited to the project with `TransactionalEmailEmailSmtpCreate` and/or `TransactionalEmailEmailApiCreate`, and
  optionally a `scaleway_iam_api_key` whose secret goes to a caller-owned Secret Manager secret (`secret_id`); the secret in
  state needs `allow_secret_in_state = true` (`DEVIATION(terraform-security)`).
- Checks `domain_validated`, `dmarc_policy`, `api_key_expiry`; unit tests with a mock provider; an integration fixture
  `tests/integration` (real domain under `tfmod-it.leminnov.net`, no email sent); `examples/minimal`, `examples/complete`;
  README with compatibility table, `TESTING.md`, `SECURITY.md`.
- Inputs (10): `project_id`, `region`, `tags`, `domain_name`, `accept_tos`, `dns`, `validation_timeout`, `webhooks`,
  `blocked_emails`, `sending_access`. Outputs (12): `domain_id`, `domain_name`, `validated`, `dns_records`,
  `dns_record_ids`, `smtp`, `webhook_ids`, `blocked_list_ids`, `iam_application_id`, `iam_policy_id`,
  `iam_api_key_access_key`, `iam_api_key_secret_key` (sensitive).
- Provider floor `scaleway/scaleway ~> 2.93`; OpenTofu/Terraform `>= 1.11.0`.

State (`terraform-security`): no secret input and no secret by default. DKIM public key, SPF/DMARC values, the SMTP user
(the project ID), SNS ARNs and blocked email addresses (personal data) are in state, not secret. IAM API key: with `secret_id` the key
is not in state; without it (`allow_secret_in_state = true`) it is (sensitive, **DEVIATION**).

Not in scope (see design): offer subscriptions (the provider has no resource, only a data source and an action). A subscription is a prerequisite: the domain cannot be created without one (HTTP 403, found by the real run); the free `essential` offer is enough, sending email, dedicated IPs/pools, SNS topic and Secret Manager secret creation, DNS zone creation.

## Capabilities

### New Capabilities
- `module-contract`: tool/provider versions, inputs and outputs, defaults, no provider/backend, secrets and state, checks.
- `domain`: the TEM domain, validation wait, webhooks and blocked list entries.
- `dns-records`: the DNS contract (external, autoconfig, records), record set and names, DMARC policy.
- `access`: optional least-privilege sending identity with the key secret in Secret Manager.

### Modified Capabilities
None (no specs exist yet).

## Impact

New files: `versions.tf`, `variables.tf`, `main.tf`, `dns.tf`, `locals.tf`, `checks.tf`, `outputs.tf`,
`tests/main.tftest.hcl`, `tests/integration/`, `examples/minimal`, `examples/complete` (each with `providers.tf`), `README.md`.
Consumers need provider >= 2.93.0. Cost: the module creates no billed TEM resource (prerequisite: the free `essential` offer, 300 emails/month,
5 domains, 1 webhook and no custom blocklist per project); IAM objects are free; a Secret Manager secret version is billed monthly. Changing `domain_name` or `project_id`
revokes and recreates the domain, stops all sending from it and requires its DNS to be validated again; destroying the module leaves DNS the caller published (`external` mode) dangling.
Standards applied: `terraform-versioning`, `terraform-providers`, `terraform-variables`, `terraform-outputs`,
`terraform-security`, `terraform-testing`, `terraform-state`, `terraform-module-structure`, `quality-simplicity`,
`quality-efficiency`, `quality-security`, `quality-production-readiness`.
