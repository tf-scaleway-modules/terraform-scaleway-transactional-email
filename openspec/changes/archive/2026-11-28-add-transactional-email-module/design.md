# Design

## Context

Greenfield module `scaleway-transactional-email` (reference architecture: `scaleway-redis`, IAM/Secret Manager pattern of
`scaleway-gen-ai`). Facts below were read in the provider Go source at tag `v2.93.0`
(`internal/services/tem/{domain,domain_validation,webhook,blockedlist}.go`, `domain/record.go`, `iam/api_key.go`) and in the
Scaleway CLI (`scw tem offers list`, `scw tem domain list region=...`, `scw iam permission-set list`, 2026-11-28); nothing
was guessed. The provider clone is shallow (no history, no CHANGELOG), so the version that introduced each resource cannot be
read from source: the table gives what is verified (`<= 2.93.0`, the checked tag) and the floor is that tag.

## Goals / Non-Goals

**Goals:** a validated sending domain with a DNS contract that is robust for three kinds of consumers; DMARC always present;
bounded and asserted validation; no secret in state by default; least-privilege sending identity; no perpetual diff.

**Non-Goals / Deferred:**

| Item | Decision | Reason |
|------|----------|--------|
| Offer subscription (`essential`/`scale`) | Not managed; a **prerequisite** | No resource in 2.93.0: only the data source `scaleway_tem_offer_subscription` and the action `scaleway_tem_update_offer_subscription`, and "there is no API to cancel an offer subscription" (`descriptions/`). Found by the real run: without a subscription `CreateDomain` answers HTTP 403 "No active offer subscription for the project", so the project must be subscribed first (`scw tem offer-subscriptions update name=essential`, free, no commitment: 300 emails/month, 5 domains, 1 webhook per domain, **0 custom blocklists**; `scale` is billed and commits 30 days). The module does not read it either: a data source scoped to a check is "reloaded to verify a check block" at every plan, so the second plan is never empty (real run); the run.sh preflight and the README cover it |
| Sending email, pools, dedicated IPs | Out of scope | Runtime concern of the application; the module only enables sending |
| DNS zone, SNS topic, Secret Manager secret creation | Caller owns them | Different lifecycles; the module takes `dns.zone`, `sns_arn`, `secret_id` |
| `region` other than `fr-par` | Rejected | `scw tem domain list region=nl-ams` and `pl-waw` answer "Unknown service"; the CLI offers `fr-par` and `all` |
| `scaleway_tem_domain.reputation`, `last_error` (deprecated) | Not exposed | Runtime data / deprecated |

## Decisions

### D1. Resources, arguments, provider version

| Resource | Arguments used | Notes (ForceNew, read-back) | Introduced |
|---|---|---|---|
| `scaleway_tem_domain.this` | `name` (ForceNew), `accept_tos` (ForceNew, schema rejects `false`; read back as `true`), `autoconfig` (default `false`, updatable in place, waits for autoconfiguring), `project_id` (ForceNew), `region`, `timeouts` left default (create 60 min) | Computed: `status`, `spf_value`, `dkim_name`, `dkim_config`, `dmarc_name`, `dmarc_config` (`v=DMARC1; p=none`), `mx_config` (`blackhole.tem.scaleway.com.`), `mx_priority`, `smtp_*`, `smtps_*`, `smtps_auth_user` (= project ID). Delete revokes (`RevokeDomain`) and waits | <= 2.93.0 |
| `scaleway_tem_domain_validation.this` (`for_each` 0/1) | `domain_id` (ForceNew; the regional ID read back as `<region>/<uuid>`), `region`, `timeout` (seconds, ForceNew, default 300) | Create polls `CheckDomain` until the status leaves `pending`/`unchecked`/`autoconfiguring`, **ignores the retry error**, then errors if still pending; any other status (`invalid`, `locked`...) is accepted. `validated` = status `checked` on read. Delete only clears the ID | <= 2.93.0 |
| `scaleway_domain_record.this` (`for_each` over spf/dkim/dmarc/mx) | `dns_zone` (ForceNew), `name` (ForceNew, trailing dot and zone suffix normalised by a DiffSuppressFunc), `type` (ForceNew), `data` (DiffSuppress normalises FQDN data), `ttl` (default 3600, 60-2592000), `priority` (MX), `project_id` | No `ForceNew` on `data`/`ttl`: in-place updates | <= 2.93.0 |
| `scaleway_tem_webhook.this` (`for_each`) | `domain_id` (ForceNew), `name` (3-127, optional computed), `event_types` (list, >= 1, `unknown_type` rejected), `sns_arn` (3-127), `project_id`, `region` | Updated in place; delete ignores 404 | <= 2.93.0 |
| `scaleway_tem_blocked_list.this` (`for_each`) | `domain_id` (ForceNew, regional ID required: `regional.ParseID`), `email`, `type` (`mailbox_full` or `mailbox_not_found`), `reason` (default `manual_block`) all ForceNew, `project_id`, `region` | No update path: any change replaces the entry; read lists by email and drops the entry from state when empty | <= 2.93.0 |
| `scaleway_iam_application.this`, `scaleway_iam_policy.this` (`for_each` 0/1) | `name`, `description`, `tags`, policy `application_id`, `rule { project_ids, permission_set_names }` | Permission sets verified by `scw iam permission-set list`: `TransactionalEmailEmailSmtpCreate`, `TransactionalEmailEmailApiCreate` | <= 2.93.0 |
| `scaleway_iam_api_key.this` (`for_each` 0/1) | `application_id`, `description`, `expires_at`, `default_project_id`, `secret_id` | With `secret_id` the provider stores the secret key as a Secret Manager secret version and not in state (`iam/api_key.go`, create) | `secret_id` 2.88.0 |

Provider floor: `~> 2.93`, the version whose source was verified (the lowest feature floor known is 2.88.0 for
`iam_api_key.secret_id`). Required: `>= 1.11.0` for consistency with the family (no write-only argument is used: the module has
no secret input).

### D2. DNS contract (decision: one `dns` object with a mode)

`dns = optional object({ mode = "external" | "autoconfig" | "records", zone, ttl, mx, allow_apex, dmarc_record })`, default `{ mode = "external" }`.

| Mode | Domain `autoconfig` | Module creates | `dns_records` output | Validation wait default |
|---|---|---|---|---|
| `external` (default) | `false` | nothing | the records to publish | 0 (nothing the module can wait for) |
| `autoconfig` | `true` | nothing (Scaleway writes them in its own zone) | informational | 300 s |
| `records` | `false` | `scaleway_domain_record` SPF, DKIM, DMARC, MX (opt-in) in `dns.zone` | the created records | 300 s |

Why this shape: three consumer situations (zone on Scaleway DNS and happy with autoconfig; zone on Scaleway DNS but records
managed by Terraform with TTL and DMARC control; zone elsewhere) map to one enumerated mode, so illegal combinations are caught by
variable validations instead of two interacting booleans. `external` is the default so that the module never writes DNS unasked
(`quality-security`). The set is the same in every mode and exposed by one output, which also lets an external-DNS stack
(`for_each` over `dns_records`) consume it.

Record set (values from the domain, all known after create; keys static so `for_each` is known at plan):
- `spf`: `TXT` at the domain, data `spf_value` (`v=spf1 include:_spf.tem.scaleway.com -all`). An existing SPF TXT at the same name must
  be merged by the caller (a domain can only carry one SPF record): documented.
- `dkim`: `TXT` at `dkim_name`, data `dkim_config`.
- `dmarc`: `TXT` at `dmarc_name`, data `dns.dmarc_record`, else `v=DMARC1; p=quarantine` (`records`, `external`), else the provider's `dmarc_config` (`autoconfig`, `p=none` written by Scaleway). Decision (review B2): Scaleway's `p=none` only monitors; the module default enforces, `p=none` is an explicit choice flagged by the check `dmarc_policy`. Scaleway's validation checks the presence of the record, not its policy (to be confirmed by the real run).
- `mx`: only when `dns.mx = true`: `MX` at the domain, data `mx_config`, priority `mx_priority` (provider docs: suitable for
  `scaleway_domain_record`). Default `false`: the blackhole MX redirects incoming mail of the domain, which is wrong for a domain that
  receives mail; opt-in for a send-only sub-domain.
- Apex (review): in `records` mode `domain_name == dns.zone` needs `dns.allow_apex = true`: a second SPF TXT at an apex is an SPF permerror for the whole zone.
- Names are made relative to `dns.zone` in `locals.tf` (trailing dot and zone suffix removed; the domain itself becomes `""`), so the
  value sent is the one the API reads back.
- **Autoconfig is not tested on a real zone** (review): the records Scaleway writes are outside Terraform state and would stay in the production zone `leminnov.net`. The provider's own test uses a delegated `scaleway_domain_zone`. Autoconfig is unit-tested only and documented as unverified; the fixture runs `records` mode.

### D3. Validation wait and assertion

`validation_timeout` (seconds, `null` = 300 when `dns.mode != external`, else 0; 0 = no wait; max 3600). The validation resource is created
only when the effective timeout is > 0 and `depends_on` the records. Because the provider swallows a terminal non-`checked` status,
`scaleway_tem_domain_validation.this` has a `postcondition` `self.validated`: the apply fails with a message naming SPF/DKIM. A failed
validation stays in state with `validated = false`; after the DNS is fixed the next refresh reads `checked` and the postcondition passes
without replacement. The check `domain_validated` warns on the domain `status != "checked"` (external DNS, expired DNS later). A change of
`validation_timeout` replaces the validation resource (ForceNew `timeout`): harmless (delete is a no-op, create re-checks).

No `domain_status` output (found by the real run): the status changes by itself after the apply (`unchecked` to `checked`), so an output of it makes every second plan non-empty. The check `domain_validated` reads the resource instead.

### D4. Webhooks, blocked list

`webhooks` map keyed like the resource (`name` defaults to the key, 3-127), `blocked_emails` map (`email`, `type`, `reason`). Both
use the regional domain ID output of the domain (`scaleway_tem_domain.this.id`, `<region>/<uuid>`, the form the provider reads back).
Blocked list entries have no update path: every change is a replacement of that entry only (documented).

### D5a. Review adoptions (paladin B1, B2, P1-P6)
B1 real-key needle, B2 enforcing DMARC default, apex flag, autoconfig trial dropped, P1 DNS guard in `run.sh`, P4/P6 documentation of dangling DNS and of the revocation by `domain_name`/`project_id` edits. P3 does not apply (no shared singleton); P5: no recipient and no email.

### D5. Sending identity (`sending_access`, null by default)

Same shape as `iam_access` of `scaleway-gen-ai`: application + policy with one rule scoped to `project_ids = [var.project_id]` (never
the organization; `project_id` required) and permission sets derived from `protocols` (`smtp` ->
`TransactionalEmailEmailSmtpCreate`, `api` -> `TransactionalEmailEmailApiCreate`, default `["smtp"]`); optional `api_key` with
`expires_at`, `secret_id` (UUID or `<region>/<uuid>` of a caller-owned secret) and `allow_secret_in_state`. SMTP: user = project ID
(`smtp.auth_user` output), password = the key secret. The API key is not scoped to a domain: it can send as any validated domain of the
project (documented limit of the permission model).

### D6. State and perpetual diff

- Nothing secret except, opt-in, the IAM key secret (**DEVIATION(terraform-security)**: `iam_api_key` has no write-only argument; the
  `secret_id` path keeps it out of state and is tested with a sentinel in the integration run).
- Values are sent in the form read back: regional domain ID, relative record names, `accept_tos = true` read back as `true`,
  `autoconfig` read back from the API, `dmarc_record` compared as text. TXT `data` is passed as returned by the API (no added
  quotes); the empty second plan of the real run is the proof, with a fallback to a documented `ignore_changes` only if it fails.
- Replacement paths documented in README and descriptions: `domain_name`/`project_id` (domain revoked and recreated, DNS validated
  again), `dns.zone` and record names (record replaced), blocked list entries, `validation_timeout`.
- `autoconfig` toggled in place by `dns.mode`: moving `records` -> `autoconfig` while records exist makes Scaleway and Terraform both
  own the same names; the module does not orchestrate it, README documents removing records first (destroy then apply).

### D7. Guards

Variable validations: region, project_id, tags, domain_name, accept_tos, dns (mode, zone/mode, domain under zone, ttl, mx/dmarc only
outside autoconfig, dmarc format), validation_timeout (range, not > 0 with external), webhooks (key, event types, ARN, name), blocked
emails (email, type), sending_access (name, protocols, project_id, expires_at, secret_id, opt-in). Postcondition on the validation.
Checks: `domain_validated`, `dmarc_policy` (effective policy `none`), `api_key_expiry`. `module-structure`: provider/backend-free;
no `local-exec`.

### D8. Verification plan (Phase C, real account, fr-par)

Domain `<suffix>.tem.tfmod-it.leminnov.net` in zone `leminnov.net` only under `tfmod-it.leminnov.net`: DNS scope guard (P1: the plan JSON must contain only creates/deletes of `scaleway_domain_record` in `leminnov.net` with a name under `tfmod-it` containing the run suffix, else abort before apply; no sub-zone), apply `records` mode, bounded
validation wait (<= 10 min), `scw tem domain get` and `scw dns record list` assertions, second plan empty, destroy (domain revoked, records removed; a surviving `tfmod-it` record on failed destroy is reported loudly), leftover listing (TEM domains by name, DNS records under the
run label, IAM application, secret). No real recipient (P5): no email is sent, no webhook and no blocked entry in the real run (the free offer allows no custom blocklist). A preflight aborts before any create unless the project has an offer subscription; the run never subscribes by itself (an irreversible account change, done once by hand with the free `essential` offer). `complete` (P2): sending identity with `secret_id`; the REAL key secret is read from Secret Manager into a 0600 file under `$work`, positive control first (the SMTP AUTH handshake with user = project ID and that secret succeeds, then QUIT: nothing is sent; the access key is also found in state), then searched in the plan JSON, every unzipped plan member, state, outputs and logs. No allowed location: the secret is expected nowhere. Cost: 0 for TEM
(`essential`, free, not cancellable once subscribed), secret version a few cents/month deleted by the run. Duration 5-15 min depending on DNS propagation.

## DEVIATION list

| Spec | Deviation | Where |
|---|---|---|
| `terraform-security` | IAM API key secret in state when `allow_secret_in_state = true` and no `secret_id` (no write-only argument in `scaleway_iam_api_key`) | `main.tf` comment, `SECURITY.md`, README |

## Risks

| Risk | Mitigation |
|---|---|
| Autoconfig may not work for a sub-domain that is not its own Scaleway zone | Fixture uses `records`; Phase C measures autoconfig once; README states the requirement |
| TXT data normalisation differences cause a perpetual diff | Empty second plan is a Phase C gate; fix before release |
| Validation never succeeds (DNS propagation) | Bounded timeout, postcondition, check `domain_validated`, `external` default does not wait |
| Revoked domains linger on the account | Unique suffix per run; leftover listing prints the TEM domains by name (a revoked domain may remain listed: reported, not deleted) |
