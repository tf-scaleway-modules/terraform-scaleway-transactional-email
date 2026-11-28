# Full surface: the DNS records created in a Scaleway zone, a bounded validation wait, an enforcing
# DMARC policy, an optional blocked list entry and webhook (the offer limits apply) and a sending identity whose API key is
# written to Secret Manager. No email is sent.

variable "project_id" {
  description = "Project of the domain and of the sending identity (the IAM policy is scoped to it)."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of every resource name."
  type        = string
  default     = "tfmod-transactional-email-it-example"
}

variable "domain_name" {
  description = "Sending domain, a sub-domain of dns_zone."
  type        = string
}

variable "dns_zone" {
  description = "Scaleway DNS zone in which the SPF, DKIM and DMARC records are created."
  type        = string
}

variable "api_key_expires_at" {
  description = "Expiry of the sending API key (UTC, YYYY-MM-DDTHH:MM:SSZ)."
  type        = string
}

variable "blocked_email" {
  description = "Address to block for the domain (use a reserved example.com address). null creates none: custom blocklists need the scale offer (billed)."
  type        = string
  default     = null
}

variable "webhook_sns_arn" {
  description = "ARN of a Topics and Events (SNS) topic for the delivery webhook. null creates no webhook."
  type        = string
  default     = null
}

resource "scaleway_secret" "api_key" {
  name        = "${var.name_prefix}-sending-key"
  description = "Secret key of the Transactional Email sending API key"
  project_id  = var.project_id
  tags        = ["purpose=module-test"]
}

module "tem" {
  source = "../../"

  project_id  = var.project_id
  domain_name = var.domain_name
  accept_tos  = true

  dns = {
    mode         = "records"
    zone         = var.dns_zone
    ttl          = 300
    dmarc_record = "v=DMARC1; p=quarantine"
  }
  validation_timeout = 600

  blocked_emails = var.blocked_email == null ? {} : {
    example = { email = var.blocked_email, type = "mailbox_not_found" }
  }

  webhooks = var.webhook_sns_arn == null ? {} : {
    delivery = {
      event_types = ["email_delivered", "email_dropped"]
      sns_arn     = var.webhook_sns_arn
    }
  }

  tags = ["purpose=module-test"]
  sending_access = {
    name = "${var.name_prefix}-sending"
    api_key = {
      expires_at = var.api_key_expires_at
      secret_id  = scaleway_secret.api_key.id
    }
  }
}
