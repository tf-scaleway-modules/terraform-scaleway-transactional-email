# domain Specification

## Purpose
The Transactional Email sending domain with explicit terms acceptance, a bounded and asserted validation, and optional webhooks and blocked list entries.

## Requirements

### Requirement: One sending domain
The module SHALL create one `scaleway_tem_domain.this` with `name = domain_name`, `accept_tos = true`, `project_id`, `region` and `autoconfig = (dns.mode == "autoconfig")`. `domain_name` SHALL be a lowercase fully qualified domain name without trailing dot and `accept_tos` SHALL be `true`.

#### Scenario: Invalid domain name
- **WHEN** `domain_name = "Mail.Example.com."`
- **THEN** the plan is rejected with "domain_name must be a lowercase fully qualified domain name without trailing dot."

#### Scenario: Terms not accepted
- **WHEN** `accept_tos = false`
- **THEN** the plan is rejected with "accept_tos must be true: the Scaleway Terms of Service must be accepted to use Transactional Email."

#### Scenario: Autoconfig derived
- **WHEN** `dns = { mode = "autoconfig" }`
- **THEN** the domain is planned with `autoconfig = true`; with any other mode `false`

### Requirement: Replacement of the domain is documented
`domain_name`, `project_id` and `accept_tos` are ForceNew on the domain and destroying it revokes the domain, which stops all sending from that domain until the replacement is validated; the README and the descriptions of `domain_name` and `project_id` SHALL say so, and that destroying the module leaves DNS records the caller published (`external` mode) pointing at a revoked domain, to be removed by the caller.

#### Scenario: Domain renamed
- **WHEN** `domain_name` changes
- **THEN** the plan shows the domain replaced (revoked and recreated), its validation and webhooks replaced, and the README warns that DNS must be validated again

### Requirement: Bounded, asserted validation
`scaleway_tem_domain_validation.this` SHALL exist only when the effective timeout is greater than 0, with `domain_id` of the domain, `timeout` the effective timeout and `depends_on` the DNS records. `validation_timeout` is `null` or 0 to 3600 seconds; `null` means 300 when `dns.mode` is not `external` and 0 otherwise. A positive explicit value with `dns.mode = "external"` SHALL be rejected. A postcondition `self.validated` SHALL fail the apply when the domain is not `checked`.

#### Scenario: Default wait with records
- **WHEN** `dns = { mode = "records", zone = "example.com" }` and `validation_timeout = null`
- **THEN** one validation with `timeout = 300` is planned

#### Scenario: No wait with external DNS
- **WHEN** `dns = { mode = "external" }` and `validation_timeout = null`
- **THEN** no validation resource is planned and `validated` is `null`

#### Scenario: Explicit wait with external DNS
- **WHEN** `dns = { mode = "external" }` and `validation_timeout = 600`
- **THEN** the plan is rejected with "validation_timeout > 0 needs DNS the module or Scaleway controls: use dns.mode autoconfig or records, or null/0 with external DNS."

#### Scenario: Out of range
- **WHEN** `validation_timeout = 7200`
- **THEN** the plan is rejected with "validation_timeout must be null or between 0 and 3600 seconds."

#### Scenario: Validation did not succeed
- **WHEN** the validation reads `validated = false` (mock, applied)
- **THEN** the run fails with "Domain validation did not succeed: check the SPF and DKIM records of the domain."

### Requirement: Webhooks
For each entry of `webhooks` (key `^[a-z0-9][a-z0-9-]{2,62}$`) the module SHALL create a `scaleway_tem_webhook.this` on the domain with `name` (default the key, 3-127 characters), `event_types` (non-empty subset of `email_queued`, `email_dropped`, `email_deferred`, `email_delivered`, `email_spam`, `email_mailbox_not_found`, `email_blocklisted`, `blocklist_created`) and `sns_arn` (3-127 characters). Default `{}`.

#### Scenario: One webhook
- **WHEN** `webhooks = { delivery = { event_types = ["email_delivered"], sns_arn = "<arn>" } }`
- **THEN** one webhook named `delivery` on the domain is planned and `webhook_ids["delivery"]` is output

#### Scenario: Invalid key
- **WHEN** a webhooks key is `Delivery_Events`
- **THEN** the plan is rejected with "webhooks keys must be lowercase letters, digits and hyphens (3-63 characters)."

#### Scenario: Unknown or empty event types
- **WHEN** `event_types = []` or contains `unknown_type`
- **THEN** the plan is rejected with "webhooks event_types must be a non-empty list of email_queued, email_dropped, email_deferred, email_delivered, email_spam, email_mailbox_not_found, email_blocklisted or blocklist_created."

#### Scenario: Invalid ARN or name
- **WHEN** `sns_arn` or `name` is shorter than 3 or longer than 127 characters
- **THEN** the plan is rejected with "webhooks sns_arn and name must be 3-127 characters."

### Requirement: Blocked list
For each entry of `blocked_emails` the module SHALL create a `scaleway_tem_blocked_list.this` on the domain with `email`, `type` (`mailbox_full` or `mailbox_not_found`) and `reason` (default `manual_block`). Default `{}`.

#### Scenario: One entry
- **WHEN** `blocked_emails = { bounce = { email = "gone@example.com", type = "mailbox_not_found" } }`
- **THEN** one entry with reason `manual_block` is planned and `blocked_list_ids["bounce"]` is output

#### Scenario: Invalid email
- **WHEN** `email = "not-an-email"`
- **THEN** the plan is rejected with "blocked_emails email must be a valid email address."

#### Scenario: Invalid type
- **WHEN** `type = "spam"`
- **THEN** the plan is rejected with "blocked_emails type must be mailbox_full or mailbox_not_found."
