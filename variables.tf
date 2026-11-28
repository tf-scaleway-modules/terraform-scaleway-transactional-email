# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              INPUT VARIABLES                                 ║
# ║                                                                              ║
# ║  Configurable parameters for Scaleway Transactional Email (TEM) of one       ║
# ║  sending domain. Variables are organized by theme with validation.           ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Project and Location
# ==============================================================================

variable "project_id" {
  description = "Scaleway Project ID (UUID) of the domain. `null` uses the default project of the provider configuration. Required by `sending_access` (its policy is scoped to one project). Changing it REVOKES the domain and creates another one: all sending from the domain stops until the new domain is validated."
  type        = string
  default     = null

  validation {
    condition     = var.project_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.project_id))
    error_message = "project_id must be a UUID or null."
  }
}

variable "region" {
  description = "Scaleway region of the domain. `null` uses the region of the provider configuration, which must then be `fr-par`: Transactional Email is only offered there."
  type        = string
  default     = null

  validation {
    condition     = var.region == null || var.region == "fr-par"
    error_message = "region must be null or fr-par (Transactional Email is only offered in fr-par)."
  }
}

variable "tags" {
  description = "Tags of the IAM application and policy of `sending_access`, as `key=value` strings. Transactional Email resources have no tags."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for t in var.tags : can(regex("^[^=]+=.*$", t))])
    error_message = "tags must be a list of key=value strings."
  }
}

# ==============================================================================
# Domain
# ==============================================================================

variable "domain_name" {
  description = "Sending domain, a lowercase fully qualified domain name without trailing dot (for example `mail.example.com`). Changing it REVOKES the domain and creates another one: all sending from the old domain stops, and its DNS records must be published and validated again. Destroying the module also revokes the domain; DNS records you published yourself (`dns.mode = \"external\"`) stay in place, pointing at a revoked domain: remove them."
  type        = string

  validation {
    condition     = length(var.domain_name) <= 253 && can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.domain_name))
    error_message = "domain_name must be a lowercase fully qualified domain name without trailing dot."
  }
}

variable "accept_tos" {
  description = "Explicit acceptance of the Scaleway Terms of Service for Transactional Email. Must be `true`; there is no default on purpose."
  type        = bool

  validation {
    condition     = var.accept_tos
    error_message = "accept_tos must be true: the Scaleway Terms of Service must be accepted to use Transactional Email."
  }
}

# ==============================================================================
# DNS
# ==============================================================================

variable "dns" {
  description = <<-EOT
    How the DNS records of the domain (SPF, DKIM, DMARC, optional MX) are provided. `mode`:
    `external` (default) creates nothing and lists the records in the `dns_records` output for your DNS provider; `records` creates them in the Scaleway DNS zone `zone`; `autoconfig` lets Scaleway write them in its own zone (needs a zone managed by Scaleway; not verified against a real zone by this module's tests).
    `ttl` (60-2592000, default 3600). `mx` (default false) adds the Scaleway blackhole MX at the domain: leave it off for a domain that receives mail. `allow_apex` (default false) allows `domain_name` to equal `zone` in `records` mode; a second SPF record at an apex that already has one breaks the SPF of the whole zone. `dmarc_record` replaces the default DMARC value `v=DMARC1; p=quarantine` (`records` and `external`); `p=none` only monitors and is flagged by the `dmarc_policy` check.
    Removing a record or changing `zone` replaces it. Moving from `records` to `autoconfig` while the records exist makes Scaleway and Terraform own the same names: destroy the records first. Destroying the module deletes the records it created, but never the ones you published yourself.
  EOT
  type = object({
    mode         = optional(string, "external")
    zone         = optional(string)
    ttl          = optional(number, 3600)
    mx           = optional(bool, false)
    allow_apex   = optional(bool, false)
    dmarc_record = optional(string)
  })
  default = {}

  validation {
    condition     = contains(["external", "autoconfig", "records"], var.dns.mode)
    error_message = "dns.mode must be external, autoconfig or records."
  }

  validation {
    condition     = (var.dns.mode == "records") == (var.dns.zone != null)
    error_message = "dns.zone is required with mode records and not allowed with the other modes."
  }

  validation {
    condition     = var.dns.zone == null || var.domain_name == var.dns.zone || endswith(var.domain_name, ".${var.dns.zone}")
    error_message = "domain_name must be dns.zone or a sub-domain of it."
  }

  validation {
    condition     = var.dns.ttl >= 60 && var.dns.ttl <= 2592000
    error_message = "dns.ttl must be between 60 and 2592000."
  }

  validation {
    condition     = var.dns.mode != "autoconfig" || (!var.dns.mx && var.dns.dmarc_record == null)
    error_message = "dns.mx and dns.dmarc_record are not allowed with mode autoconfig: Scaleway writes the records."
  }

  validation {
    condition     = var.dns.dmarc_record == null || can(regex("^v=DMARC1;\\s*p=(none|quarantine|reject)(;.*)?$", var.dns.dmarc_record))
    error_message = "dns.dmarc_record must start with v=DMARC1; and set p=none, quarantine or reject."
  }

  validation {
    condition     = !var.dns.allow_apex || var.dns.mode == "records"
    error_message = "dns.allow_apex is only allowed with mode records."
  }

  validation {
    condition     = var.dns.mode != "records" || var.dns.zone == null || var.domain_name != var.dns.zone || var.dns.allow_apex
    error_message = "dns.allow_apex = true is required in mode records when domain_name equals dns.zone: a second SPF record at the apex breaks the SPF of the zone."
  }
}

variable "validation_timeout" {
  description = "Seconds to wait for Scaleway to validate the DNS records of the domain (0 to 3600). `null` waits 300 seconds when `dns.mode` is `records` or `autoconfig` and does not wait with `external`; 0 never waits. A positive value needs DNS the module or Scaleway controls. The apply fails when the domain is not validated at the end. Changing it re-runs the (idempotent) validation."
  type        = number
  default     = null

  validation {
    condition     = var.validation_timeout == null || (var.validation_timeout >= 0 && var.validation_timeout <= 3600)
    error_message = "validation_timeout must be null or between 0 and 3600 seconds."
  }

  validation {
    condition     = coalesce(var.validation_timeout, 0) == 0 || var.dns.mode != "external"
    error_message = "validation_timeout > 0 needs DNS the module or Scaleway controls: use dns.mode autoconfig or records, or null/0 with external DNS."
  }
}

# ==============================================================================
# Webhooks and blocked list
# ==============================================================================

variable "webhooks" {
  description = "Webhooks of the domain keyed by a name (lowercase letters, digits, hyphens; 3-63 characters), pushing `event_types` (`email_queued`, `email_dropped`, `email_deferred`, `email_delivered`, `email_spam`, `email_mailbox_not_found`, `email_blocklisted`, `blocklist_created`) to the Scaleway Topics and Events (SNS) topic `sns_arn`. `name` (3-127 characters) defaults to the key. Updated in place."
  type = map(object({
    name        = optional(string)
    event_types = list(string)
    sns_arn     = string
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.webhooks) : can(regex("^[a-z0-9][a-z0-9-]{2,62}$", k))])
    error_message = "webhooks keys must be lowercase letters, digits and hyphens (3-63 characters)."
  }

  validation {
    condition = alltrue([
      for w in values(var.webhooks) :
      length(w.event_types) > 0 && alltrue([for e in w.event_types : contains(["email_queued", "email_dropped", "email_deferred", "email_delivered", "email_spam", "email_mailbox_not_found", "email_blocklisted", "blocklist_created"], e)])
    ])
    error_message = "webhooks event_types must be a non-empty list of email_queued, email_dropped, email_deferred, email_delivered, email_spam, email_mailbox_not_found, email_blocklisted or blocklist_created."
  }

  validation {
    condition = alltrue([
      for w in values(var.webhooks) :
      length(w.sns_arn) >= 3 && length(w.sns_arn) <= 127 && (w.name == null || (length(w.name) >= 3 && length(w.name) <= 127))
    ])
    error_message = "webhooks sns_arn and name must be 3-127 characters."
  }
}

variable "blocked_emails" {
  description = "Addresses blocked for the domain, keyed by a name. `type` is `mailbox_full` or `mailbox_not_found`; `reason` defaults to `manual_block`. Entries cannot be updated: any change replaces that entry. The addresses are personal data and land in state."
  type = map(object({
    email  = string
    type   = string
    reason = optional(string, "manual_block")
  }))
  default = {}

  validation {
    condition     = alltrue([for b in values(var.blocked_emails) : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", b.email))])
    error_message = "blocked_emails email must be a valid email address."
  }

  validation {
    condition     = alltrue([for b in values(var.blocked_emails) : contains(["mailbox_full", "mailbox_not_found"], b.type)])
    error_message = "blocked_emails type must be mailbox_full or mailbox_not_found."
  }
}

# ==============================================================================
# Sending access (optional)
# ==============================================================================

variable "sending_access" {
  description = "Optional identity to send email: an IAM application and a policy scoped to `project_id` (required) with `TransactionalEmailEmailSmtpCreate` (`protocols` contains `smtp`, the default) and/or `TransactionalEmailEmailApiCreate` (`api`), and optionally an API key (`api_key`). SMTP user is the project ID (`smtp.auth_user` output), the password is the key secret. The key is not limited to this domain: it sends as any validated domain of the project. The key secret is written to the Secret Manager secret `api_key.secret_id`, so it stays out of the state; without `secret_id` it lands in the state and needs `api_key.allow_secret_in_state = true`. Creating IAM objects needs organization-scoped IAM rights: apply it from a separate, gated stack. `null` creates nothing."
  type = object({
    name        = optional(string, "transactional-email-sending")
    description = optional(string, "Sends email through Scaleway Transactional Email")
    protocols   = optional(list(string), ["smtp"])
    api_key = optional(object({
      description           = optional(string, "Transactional Email sending access")
      expires_at            = optional(string)
      secret_id             = optional(string)
      allow_secret_in_state = optional(bool, false)
    }))
  })
  default = null

  validation {
    condition     = var.sending_access == null || (length(var.sending_access.name) >= 1 && length(var.sending_access.name) <= 64)
    error_message = "sending_access.name must be 1-64 characters."
  }

  validation {
    condition = var.sending_access == null || (
      length(var.sending_access.protocols) > 0 &&
      length(distinct(var.sending_access.protocols)) == length(var.sending_access.protocols) &&
      alltrue([for p in var.sending_access.protocols : contains(["smtp", "api"], p)])
    )
    error_message = "sending_access.protocols must be a non-empty list of unique values among smtp and api."
  }

  validation {
    condition     = var.sending_access == null || var.project_id != null
    error_message = "sending_access requires project_id: the policy is scoped to one project."
  }

  validation {
    condition     = try(var.sending_access.api_key.expires_at, null) == null || can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", var.sending_access.api_key.expires_at))
    error_message = "expires_at must be a UTC timestamp YYYY-MM-DDTHH:MM:SSZ."
  }

  validation {
    condition     = try(var.sending_access.api_key.secret_id, null) == null || can(regex("^([a-z]{2}-[a-z]{3}/)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.sending_access.api_key.secret_id))
    error_message = "secret_id must be a UUID or <region>/<uuid>."
  }

  validation {
    condition     = try(var.sending_access.api_key, null) == null || var.sending_access.api_key.secret_id != null || var.sending_access.api_key.allow_secret_in_state
    error_message = "An API key without secret_id stores its secret in state: set allow_secret_in_state = true to accept it, or give a Secret Manager secret_id."
  }
}
