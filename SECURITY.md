# Security

## Reporting a vulnerability

Do not open a public issue. Report it privately through
[GitHub private vulnerability reporting](https://github.com/tf-scaleway-modules/terraform-scaleway-transactional-email/security/advisories/new).
See the [organization security policy](https://github.com/tf-scaleway-modules/.github/blob/main/SECURITY.md)
for scope and response times.

## What lands in state

| Item | In state | In plan file | Mitigation |
|------|----------|--------------|------------|
| Secret inputs | None: the module has no secret input | No | Nothing to protect |
| IAM API key secret (`sending_access.api_key`) with `secret_id` | No: the provider writes it as a version of the Secret Manager secret | No | Preferred path; the secret key output is `null` |
| IAM API key secret without `secret_id` | Yes (sensitive) | Yes | `DEVIATION(terraform-security)`: `scaleway_iam_api_key` has no write-only argument (`grep WriteOnly internal/services/iam/api_key.go` in provider v2.93.0). Only with `allow_secret_in_state = true`; the integration run (`MODE=complete`) reads the real key secret from Secret Manager and searches it in every plan artifact, the state, outputs, apply and destroy logs to prove the `secret_id` path |
| `dkim_config`, `spf_value`, `dmarc_config`, `dkim_name`, `mx_config` | Yes | Yes | Public DNS data, not secret; the `dns_records` output is not sensitive |
| `smtps_auth_user` | Yes | Yes | It is the project ID, not a credential |
| Webhook `sns_arn`, blocked list addresses | Yes | Yes | A topic ARN and email addresses (personal data): keep the state encrypted with restricted access |

A saved plan file may contain write-only or provider-private values for some Scaleway resources: treat plan files as secrets and never persist or upload them.

State must be stored encrypted with restricted access. `*.tfstate*`, `*.tfvars` and plan files must never be committed.

## Email authentication

The default is safe: `dns.mode = "external"` writes nothing in DNS. SPF and DKIM are required by Scaleway to validate the domain. The module always publishes (or exposes) a DMARC record, enforcing by default (`v=DMARC1; p=quarantine`; Scaleway itself writes `p=none`); `p=none` is only an explicit `dns.dmarc_record`, and the `dmarc_policy` check warns while the effective policy is `none` (always the case with `autoconfig`). In `records` mode the apex of the zone is refused unless `dns.allow_apex = true` (a second SPF record breaks the SPF of the zone). The MX record is opt-in because a root MX would redirect the mail of a domain that receives mail. The module never sends email.

## Least privilege

- Sending identity (`sending_access`): an IAM policy scoped to `project_id` (never the organization) with only `TransactionalEmailEmailSmtpCreate` (SMTP) and/or `TransactionalEmailEmailApiCreate` (API). The SMTP user is the project ID and the password is the key secret. Creating IAM objects needs organization-scoped IAM rights: apply it from a separate, gated stack. Keys get an `expires_at` (the `api_key_expiry` check warns without one).
- Integration `least` mode: IAM permission sets `TransactionalEmailFullAccess` (project scope) and `DomainsDNSFullAccess` (names verified with `scw iam permission-set list` on 2026-11-28; `TransactionalEmailDomainFullAccess`, `TransactionalEmailWebhookFullAccess` and `TransactionalEmailBlocklistFullAccess` split it further). The mode prints `SKIPPED` until the least-privilege keys exist (`SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`). The CI keys (`SCW_*` and `SCW_*_LEAST`) are secrets of the GitHub environment `scaleway-sandbox` (restricted to `main` and `v*` tags), which only the `integration` workflow declares, and to the sandbox project, rotated at least yearly, and never printed or passed on a command line.
