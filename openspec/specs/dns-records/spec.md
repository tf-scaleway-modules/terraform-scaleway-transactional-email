# dns-records Specification

## Purpose
The DNS contract of the domain (external, Scaleway autoconfig, or records created in a Scaleway zone): record set, relative names, enforcing DMARC by default, apex protection.

## Requirements

### Requirement: DNS mode
The input `dns` SHALL be an object `{ mode, zone, ttl, mx, allow_apex, dmarc_record }` with `mode` one of `external` (default), `autoconfig`, `records`, `zone` null, `ttl` 3600, `mx` false, `allow_apex` false and `dmarc_record` null. In `external` the module SHALL create no DNS record and no DNS-related API call.

#### Scenario: Default creates no DNS
- **WHEN** `dns` is not set
- **THEN** no `scaleway_domain_record` is planned and `dns_records` still lists the SPF, DKIM and DMARC records to publish

#### Scenario: Invalid mode
- **WHEN** `dns.mode = "manual"`
- **THEN** the plan is rejected with "dns.mode must be external, autoconfig or records."

### Requirement: Records created in a Scaleway zone
With `mode = "records"` the module SHALL create one `scaleway_domain_record.this` per record of the set in `dns.zone` with `ttl = dns.ttl` and the project: `spf` (TXT at the domain, value `spf_value`), `dkim` (TXT at `dkim_name`, value `dkim_config`), `dmarc` (TXT at `dmarc_name`) and, only when `dns.mx = true`, `mx` (MX at the domain, data `mx_config`, priority `mx_priority`). Record names are relative to the zone (trailing dot and zone suffix removed, the domain itself being the empty name).

#### Scenario: Records for a sub-domain
- **WHEN** `domain_name = "x.tem.tfmod-it.leminnov.net"`, `dns = { mode = "records", zone = "leminnov.net" }`
- **THEN** three TXT records are planned in zone `leminnov.net` with names `x.tem.tfmod-it`, `<dkim>._domainkey.x.tem.tfmod-it` and `_dmarc.x.tem.tfmod-it`, TTL 3600, and `dns_record_ids` has `spf`, `dkim`, `dmarc`

#### Scenario: Apex domain with the explicit flag
- **WHEN** `domain_name = "example.com"`, `dns = { mode = "records", zone = "example.com", allow_apex = true }`
- **THEN** the SPF record name is the empty (root) name

#### Scenario: MX opt-in
- **WHEN** `dns = { mode = "records", zone = "example.com", mx = true }`
- **THEN** a fourth record of type MX with `data = mx_config` and `priority = mx_priority` is planned; without `mx` none is

#### Scenario: Zone required
- **WHEN** `mode = "records"` without `zone`, or a `zone` with another mode
- **THEN** the plan is rejected with "dns.zone is required with mode records and not allowed with the other modes."

#### Scenario: Domain outside the zone
- **WHEN** `domain_name = "mail.other.org"` and `dns.zone = "example.com"`
- **THEN** the plan is rejected with "domain_name must be dns.zone or a sub-domain of it."

#### Scenario: Invalid TTL
- **WHEN** `dns.ttl = 10`
- **THEN** the plan is rejected with "dns.ttl must be between 60 and 2592000."

### Requirement: The apex of the zone needs an explicit flag
In `records` mode the module SHALL reject `domain_name` equal to `dns.zone` unless `dns.allow_apex = true`: a second SPF TXT at an apex that already has one is an SPF permerror and breaks the mail of the whole zone. `allow_apex` is not allowed with the other modes.

#### Scenario: Apex refused by default
- **WHEN** `domain_name = "example.com"` and `dns = { mode = "records", zone = "example.com" }`
- **THEN** the plan is rejected with "dns.allow_apex = true is required in mode records when domain_name equals dns.zone: a second SPF record at the apex breaks the SPF of the zone."

#### Scenario: Flag outside records
- **WHEN** `dns = { mode = "external", allow_apex = true }`
- **THEN** the plan is rejected with "dns.allow_apex is only allowed with mode records."

### Requirement: Autoconfig
With `mode = "autoconfig"` the domain SHALL be created with `autoconfig = true`, so Scaleway writes the records in its own DNS zone, and the module SHALL create no record. `dns.mx` and `dns.dmarc_record` are not allowed with this mode. Autoconfig is unit-tested and documented as not verified against a real zone.

#### Scenario: Autoconfig with an override
- **WHEN** `dns = { mode = "autoconfig", dmarc_record = "v=DMARC1; p=reject" }` or `mx = true`
- **THEN** the plan is rejected with "dns.mx and dns.dmarc_record are not allowed with mode autoconfig: Scaleway writes the records."

### Requirement: DMARC always present, enforcing by default
The record set SHALL always contain DMARC. Its value is `dns.dmarc_record` when set; otherwise `v=DMARC1; p=quarantine` in the `records` and `external` modes (Scaleway's own value is `v=DMARC1; p=none`, which only monitors); in `autoconfig` Scaleway writes `p=none` and the module cannot change it. `p=none` is possible only as an explicit `dns.dmarc_record` choice (flagged by the check `dmarc_policy`). `dns.dmarc_record` SHALL match `v=DMARC1; p=none|quarantine|reject` (optional further tags).

#### Scenario: Default policy
- **WHEN** `dns = { mode = "records", zone = "example.com" }` without `dmarc_record`
- **THEN** the `dmarc` record and `dns_records["dmarc"].value` are `v=DMARC1; p=quarantine`, not the `p=none` of the domain

#### Scenario: Custom policy
- **WHEN** `dns.dmarc_record = "v=DMARC1; p=reject; rua=mailto:dmarc@example.com"`
- **THEN** the `dmarc` record and the output carry that value

#### Scenario: Explicit monitoring policy
- **WHEN** `dns.dmarc_record = "v=DMARC1; p=none"`
- **THEN** that value is used and the check `dmarc_policy` warns

#### Scenario: Invalid DMARC value
- **WHEN** `dns.dmarc_record = "p=reject"`
- **THEN** the plan is rejected with "dns.dmarc_record must start with v=DMARC1; and set p=none, quarantine or reject."

### Requirement: Records for an external DNS
`dns_records` SHALL be the same map in every mode (spf, dkim, dmarc, and mx when `dns.mx`), each `{ name, type, value, priority, ttl }` with the fully qualified name returned by the domain, so a consumer can publish it with another DNS provider.

#### Scenario: External publication
- **WHEN** the default configuration is applied (mock)
- **THEN** `dns_records["spf"].value` is the domain's `spf_value` and `dns_records["dkim"].name` is its `dkim_name`
