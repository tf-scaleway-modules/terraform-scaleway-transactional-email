<p align="center">
  <img src="https://raw.githubusercontent.com/tf-scaleway-modules/.github/main/profile/assets/modules/tf-scaleway-transactional-email-logo.png" alt="TF Scaleway Transactional Email" width="600">
</p>

# Scaleway Transactional Email Terraform Module

[![License: Apache 2.0][apache-shield]][apache]
[![OpenTofu | Terraform >= 1.11][terraform-badge]][terraform-url]
[![Scaleway provider ~> 2.93][scaleway-badge]][scaleway-url]
[![Latest release][release-badge]][release-url]

A Terraform/OpenTofu module for Scaleway Transactional Email (TEM) of one sending domain: the domain, its DNS records (SPF, DKIM, DMARC, optional MX) configured by Scaleway, created in a Scaleway DNS zone, or exposed for an external DNS, a bounded and asserted validation, optional webhooks and blocked list entries, and an optional least-privilege sending identity whose key secret stays out of the state.

## Features

- **Three DNS contracts** (`dns.mode`): `external` (default, the module writes no DNS and lists the records in `dns_records`), `records` (created in a Scaleway DNS zone) and `autoconfig` (written by Scaleway in its own zone)
- **Enforcing DMARC by default**: `v=DMARC1; p=quarantine`; `p=none` only as an explicit choice, flagged by the `dmarc_policy` check
- **Apex protection**: in `records` mode the domain cannot equal the zone unless `dns.allow_apex = true` (a second SPF record at an apex is an SPF permerror)
- **Bounded, asserted validation**: `validation_timeout`, and the apply fails when the domain is not validated
- **Explicit terms**: `accept_tos` has no default and must be `true`
- **Optional sending identity**: IAM application and project-scoped policy (`TransactionalEmailEmailSmtpCreate` and/or `TransactionalEmailEmailApiCreate`), API key secret in Secret Manager
- **Webhooks and blocked list**: optional maps (the limits of the subscribed offer apply)

## Quick Start

### Prerequisites

- OpenTofu >= 1.11.0 or Terraform >= 1.11.0
- A Scaleway account with API credentials configured for the `scaleway/scaleway` provider (`~> 2.93`, the version whose source was verified; the key secret in Secret Manager needs 2.88.0). Transactional Email is only offered in `fr-par`.

### External DNS (default)

```hcl
module "transactional_email" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-transactional-email.git?ref=v1.0.0"

  domain_name = "mail.example.com"
  accept_tos  = true
}

# Publish these records at your DNS provider, then Scaleway validates the domain.
output "dns_records" {
  value = module.transactional_email.dns_records
}
```

### Records created in a Scaleway DNS zone

```hcl
module "transactional_email" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-transactional-email.git?ref=v1.0.0"

  domain_name = "mail.example.com"
  accept_tos  = true
  dns         = { mode = "records", zone = "example.com" }
  # waits up to 300 s for the validation and fails the apply when it does not succeed
}
```

Use a sub-domain of the zone: the apex needs `dns.allow_apex = true` and an SPF record merged by hand if the apex already has one. The MX record (`dns.mx = true`) is opt-in because it redirects the incoming mail of the domain.

### Sending identity

```hcl
module "transactional_email" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-transactional-email.git?ref=v1.0.0"

  project_id  = var.project_id
  domain_name = "mail.example.com"
  accept_tos  = true

  sending_access = {
    api_key = {
      expires_at = "2027-06-01T00:00:00Z"
      secret_id  = scaleway_secret.sending_key.id # caller-owned Secret Manager secret
    }
  }
}
```

SMTP: host and ports in the `smtp` output, user = the project ID (`smtp.auth_user`), password = the secret version written to the Secret Manager secret. The key sends as any validated domain of the project.

### Replacement and destructive edits

| Change | Effect |
|--------|--------|
| `domain_name`, `project_id`, `accept_tos` | The domain is **revoked** and another one created: **all sending from the old domain stops** until the new domain is validated; its DNS records must be republished |
| `terraform destroy` / removing the module | The domain is revoked. In `external` mode the records you published stay in your DNS, pointing at a revoked domain: removing them is your job. In `records` mode the module deletes the records it created; in `autoconfig` mode the records Scaleway wrote are **not** removed by destroy (they are outside the state): delete them yourself |
| `dns.zone` or a record name | The record is replaced |
| `dns.mode` from `records` to `autoconfig` | Scaleway and Terraform own the same names: destroy the records first |
| `validation_timeout` | The (idempotent) validation is re-run |
| A `blocked_emails` entry | Replaced (no update path) |

### What lands in state

No input is a secret. The state holds public DNS values (SPF, DKIM public key, DMARC), the SMTP user (the project ID), SNS ARNs and blocked addresses (personal data): store the state encrypted. The sending key secret is **not** in state when `api_key.secret_id` is set; without it the secret lands in state and needs `allow_secret_in_state = true` (`DEVIATION(terraform-security)`: `scaleway_iam_api_key` has no write-only argument). See [SECURITY.md](SECURITY.md).

### Known limitations

- Offer subscriptions are not managed: the provider has only a data source and an action for them. A **subscription is a prerequisite**: without one creating the domain fails with HTTP 403. Subscribe once (the `essential` offer is free, 300 emails per month, 5 domains, 1 webhook and no custom blocklist per domain; the `scale` offer is billed and needed for `blocked_emails`): `scw tem offer-subscriptions update name=essential` or the provider action `scaleway_tem_update_offer_subscription`. A subscription cannot be cancelled. The limits of the offer apply to `webhooks` and `blocked_emails`.
- `autoconfig` is covered by unit tests only: it was not exercised against a real zone (the records Scaleway writes are outside Terraform state).
- The provider ignores a terminal non-validated status; the module asserts `validated` with a postcondition.

## Examples

- [`examples/minimal`](examples/minimal): external DNS
- [`examples/complete`](examples/complete): records in a Scaleway zone, enforcing DMARC, optional blocked entry and webhook, sending identity with the key in Secret Manager

## Compatibility

Records what was applied against a real account before each release (see [TESTING.md](TESTING.md)).

| Module | OpenTofu | Terraform | Provider | Examples applied |
|--------|----------|-----------|----------|------------------|
| 1.0.0 | 1.13.10 (validate, unit tests, integration, example); Terraform 1.17.2 validates the module and examples | 1.17.2 (validate only) | 2.93.0 | Applied 2026-11-28 in fr-par: integration fixture `owner` (domain `<run>.tem.tfmod-it.leminnov.net`, SPF, DKIM and `p=quarantine` DMARC records created in the Scaleway zone, validated by Scaleway within the 600 s wait, empty second plan, destroyed with the records, no leftover) and `examples/complete` through `MODE=complete` (same flow plus the sending identity: the key secret read from Secret Manager authenticates on SMTP and is absent from state, plan files, outputs and logs; empty second plan, destroyed, no leftover). `autoconfig`, webhooks, blocked entries (need the billed `scale` offer), the MX record and `least` mode are untested against a real account |

CI validates the module and every example on OpenTofu and Terraform and runs the unit suite on OpenTofu.

## Testing

See [TESTING.md](TESTING.md): `mise run test` (unit), `mise run test-integration` (real account).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_scaleway"></a> [scaleway](#requirement\_scaleway) | ~> 2.93 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_scaleway"></a> [scaleway](#provider\_scaleway) | ~> 2.93 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [scaleway_domain_record.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/domain_record) | resource |
| [scaleway_iam_api_key.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_api_key) | resource |
| [scaleway_iam_application.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_application) | resource |
| [scaleway_iam_policy.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_policy) | resource |
| [scaleway_tem_blocked_list.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/tem_blocked_list) | resource |
| [scaleway_tem_domain.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/tem_domain) | resource |
| [scaleway_tem_domain_validation.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/tem_domain_validation) | resource |
| [scaleway_tem_webhook.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/tem_webhook) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_accept_tos"></a> [accept\_tos](#input\_accept\_tos) | Explicit acceptance of the Scaleway Terms of Service for Transactional Email. Must be `true`; there is no default on purpose. | `bool` | n/a | yes |
| <a name="input_blocked_emails"></a> [blocked\_emails](#input\_blocked\_emails) | Addresses blocked for the domain, keyed by a name. `type` is `mailbox_full` or `mailbox_not_found`; `reason` defaults to `manual_block`. Entries cannot be updated: any change replaces that entry. The addresses are personal data and land in state. | <pre>map(object({<br/>    email  = string<br/>    type   = string<br/>    reason = optional(string, "manual_block")<br/>  }))</pre> | `{}` | no |
| <a name="input_dns"></a> [dns](#input\_dns) | How the DNS records of the domain (SPF, DKIM, DMARC, optional MX) are provided. `mode`:<br/>`external` (default) creates nothing and lists the records in the `dns_records` output for your DNS provider; `records` creates them in the Scaleway DNS zone `zone`; `autoconfig` lets Scaleway write them in its own zone (needs a zone managed by Scaleway; not verified against a real zone by this module's tests).<br/>`ttl` (60-2592000, default 3600). `mx` (default false) adds the Scaleway blackhole MX at the domain: leave it off for a domain that receives mail. `allow_apex` (default false) allows `domain_name` to equal `zone` in `records` mode; a second SPF record at an apex that already has one breaks the SPF of the whole zone. `dmarc_record` replaces the default DMARC value `v=DMARC1; p=quarantine` (`records` and `external`); `p=none` only monitors and is flagged by the `dmarc_policy` check.<br/>Removing a record or changing `zone` replaces it. Moving from `records` to `autoconfig` while the records exist makes Scaleway and Terraform own the same names: destroy the records first. Destroying the module deletes the records it created, but never the ones you published yourself. | <pre>object({<br/>    mode         = optional(string, "external")<br/>    zone         = optional(string)<br/>    ttl          = optional(number, 3600)<br/>    mx           = optional(bool, false)<br/>    allow_apex   = optional(bool, false)<br/>    dmarc_record = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_domain_name"></a> [domain\_name](#input\_domain\_name) | Sending domain, a lowercase fully qualified domain name without trailing dot (for example `mail.example.com`). Changing it REVOKES the domain and creates another one: all sending from the old domain stops, and its DNS records must be published and validated again. Destroying the module also revokes the domain; DNS records you published yourself (`dns.mode = "external"`) stay in place, pointing at a revoked domain: remove them. | `string` | n/a | yes |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | Scaleway Project ID (UUID) of the domain. `null` uses the default project of the provider configuration. Required by `sending_access` (its policy is scoped to one project). Changing it REVOKES the domain and creates another one: all sending from the domain stops until the new domain is validated. | `string` | `null` | no |
| <a name="input_region"></a> [region](#input\_region) | Scaleway region of the domain. `null` uses the region of the provider configuration, which must then be `fr-par`: Transactional Email is only offered there. | `string` | `null` | no |
| <a name="input_sending_access"></a> [sending\_access](#input\_sending\_access) | Optional identity to send email: an IAM application and a policy scoped to `project_id` (required) with `TransactionalEmailEmailSmtpCreate` (`protocols` contains `smtp`, the default) and/or `TransactionalEmailEmailApiCreate` (`api`), and optionally an API key (`api_key`). SMTP user is the project ID (`smtp.auth_user` output), the password is the key secret. The key is not limited to this domain: it sends as any validated domain of the project. The key secret is written to the Secret Manager secret `api_key.secret_id`, so it stays out of the state; without `secret_id` it lands in the state and needs `api_key.allow_secret_in_state = true`. Creating IAM objects needs organization-scoped IAM rights: apply it from a separate, gated stack. `null` creates nothing. | <pre>object({<br/>    name        = optional(string, "transactional-email-sending")<br/>    description = optional(string, "Sends email through Scaleway Transactional Email")<br/>    protocols   = optional(list(string), ["smtp"])<br/>    api_key = optional(object({<br/>      description           = optional(string, "Transactional Email sending access")<br/>      expires_at            = optional(string)<br/>      secret_id             = optional(string)<br/>      allow_secret_in_state = optional(bool, false)<br/>    }))<br/>  })</pre> | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags of the IAM application and policy of `sending_access`, as `key=value` strings. Transactional Email resources have no tags. | `list(string)` | `[]` | no |
| <a name="input_validation_timeout"></a> [validation\_timeout](#input\_validation\_timeout) | Seconds to wait for Scaleway to validate the DNS records of the domain (0 to 3600). `null` waits 300 seconds when `dns.mode` is `records` or `autoconfig` and does not wait with `external`; 0 never waits. A positive value needs DNS the module or Scaleway controls. The apply fails when the domain is not validated at the end. Changing it re-runs the (idempotent) validation. | `number` | `null` | no |
| <a name="input_webhooks"></a> [webhooks](#input\_webhooks) | Webhooks of the domain keyed by a name (lowercase letters, digits, hyphens; 3-63 characters), pushing `event_types` (`email_queued`, `email_dropped`, `email_deferred`, `email_delivered`, `email_spam`, `email_mailbox_not_found`, `email_blocklisted`, `blocklist_created`) to the Scaleway Topics and Events (SNS) topic `sns_arn`. `name` (3-127 characters) defaults to the key. Updated in place. | <pre>map(object({<br/>    name        = optional(string)<br/>    event_types = list(string)<br/>    sns_arn     = string<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_blocked_list_ids"></a> [blocked\_list\_ids](#output\_blocked\_list\_ids) | The IDs of the blocked list entries, keyed like the `blocked_emails` input. |
| <a name="output_dns_record_ids"></a> [dns\_record\_ids](#output\_dns\_record\_ids) | The IDs of the DNS records created by the module, keyed like `dns_records`; empty unless `dns.mode = "records"`. |
| <a name="output_dns_records"></a> [dns\_records](#output\_dns\_records) | The DNS records of the domain, the same set in every mode (`spf`, `dkim`, `dmarc`, and `mx` with `dns.mx`): fully qualified `name`, `type`, `value`, `priority` (MX only) and `ttl`. Publish them at your DNS provider with `dns.mode = "external"`. Public DNS data, not secret. |
| <a name="output_domain_id"></a> [domain\_id](#output\_domain\_id) | The ID of the Transactional Email domain, in the form `<region>/<uuid>`. |
| <a name="output_domain_name"></a> [domain\_name](#output\_domain\_name) | The sending domain. |
| <a name="output_iam_api_key_access_key"></a> [iam\_api\_key\_access\_key](#output\_iam\_api\_key\_access\_key) | Access key of the sending API key, null without `sending_access.api_key`. |
| <a name="output_iam_api_key_secret_key"></a> [iam\_api\_key\_secret\_key](#output\_iam\_api\_key\_secret\_key) | Secret key of the sending API key. Null when it was written to Secret Manager (`secret_id`) or without `sending_access.api_key`; set only with `allow_secret_in_state = true` (DEVIATION(terraform-security)). |
| <a name="output_iam_application_id"></a> [iam\_application\_id](#output\_iam\_application\_id) | ID of the sending IAM application, null without `sending_access`. |
| <a name="output_iam_policy_id"></a> [iam\_policy\_id](#output\_iam\_policy\_id) | ID of the sending IAM policy, null without `sending_access`. |
| <a name="output_smtp"></a> [smtp](#output\_smtp) | SMTP settings to send through the domain: `host`, the ports (`port`, `port_alternative`, `port_unsecure`, `smtps_port`, `smtps_port_alternative`) and `auth_user` (the project ID); the password is an IAM API key secret with the `TransactionalEmailEmailSmtpCreate` permission set. |
| <a name="output_validated"></a> [validated](#output\_validated) | Whether the domain is validated, null when the module does not wait for the validation (`validation_timeout` of 0, or `dns.mode = "external"` without wait). |
| <a name="output_webhook_ids"></a> [webhook\_ids](#output\_webhook\_ids) | The IDs of the webhooks, keyed like the `webhooks` input. |
<!-- END_TF_DOCS -->

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for details.

Copyright 2026 - This module is independently maintained and not affiliated with Scaleway.

## Disclaimer

This module is provided "as is" without warranty of any kind. Always test in non-production environments first.

---

[apache-shield]: https://img.shields.io/badge/License-Apache%202.0-blue
[apache]: https://opensource.org/licenses/Apache-2.0
[terraform-badge]: https://img.shields.io/badge/OpenTofu%20%7C%20Terraform-%E2%89%A5%201.11-7B42BC
[terraform-url]: https://opentofu.org
[scaleway-badge]: https://img.shields.io/badge/Scaleway%20provider-~%3E%202.93-4F0599
[scaleway-url]: https://registry.terraform.io/providers/scaleway/scaleway/latest
[release-badge]: https://img.shields.io/github/v/release/tf-scaleway-modules/terraform-scaleway-transactional-email?sort=semver&logo=github
[release-url]: https://github.com/tf-scaleway-modules/terraform-scaleway-transactional-email/releases
