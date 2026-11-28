# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MODULE OUTPUTS                                  ║
# ║                                                                              ║
# ║  Outputs for the domain, its DNS records and the sending identity.           ║
# ║  Only iam_api_key_secret_key is sensitive.                                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

output "domain_id" {
  description = "The ID of the Transactional Email domain, in the form `<region>/<uuid>`."
  value       = scaleway_tem_domain.this.id
}

output "domain_name" {
  description = "The sending domain."
  value       = scaleway_tem_domain.this.name
}

output "validated" {
  description = "Whether the domain is validated, null when the module does not wait for the validation (`validation_timeout` of 0, or `dns.mode = \"external\"` without wait)."
  value       = try(scaleway_tem_domain_validation.this["this"].validated, null)
}

output "dns_records" {
  description = "The DNS records of the domain, the same set in every mode (`spf`, `dkim`, `dmarc`, and `mx` with `dns.mx`): fully qualified `name`, `type`, `value`, `priority` (MX only) and `ttl`. Publish them at your DNS provider with `dns.mode = \"external\"`. Public DNS data, not secret."
  value       = local.dns_records
}

output "dns_record_ids" {
  description = "The IDs of the DNS records created by the module, keyed like `dns_records`; empty unless `dns.mode = \"records\"`."
  value       = { for k, r in scaleway_domain_record.this : k => r.id }
}

output "smtp" {
  description = "SMTP settings to send through the domain: `host`, the ports (`port`, `port_alternative`, `port_unsecure`, `smtps_port`, `smtps_port_alternative`) and `auth_user` (the project ID); the password is an IAM API key secret with the `TransactionalEmailEmailSmtpCreate` permission set."
  value = {
    host                   = scaleway_tem_domain.this.smtp_host
    port                   = scaleway_tem_domain.this.smtp_port
    port_alternative       = scaleway_tem_domain.this.smtp_port_alternative
    port_unsecure          = scaleway_tem_domain.this.smtp_port_unsecure
    smtps_port             = scaleway_tem_domain.this.smtps_port
    smtps_port_alternative = scaleway_tem_domain.this.smtps_port_alternative
    auth_user              = scaleway_tem_domain.this.smtps_auth_user
  }
}

output "webhook_ids" {
  description = "The IDs of the webhooks, keyed like the `webhooks` input."
  value       = { for k, w in scaleway_tem_webhook.this : k => w.id }
}

output "blocked_list_ids" {
  description = "The IDs of the blocked list entries, keyed like the `blocked_emails` input."
  value       = { for k, b in scaleway_tem_blocked_list.this : k => b.id }
}

output "iam_application_id" {
  description = "ID of the sending IAM application, null without `sending_access`."
  value       = try(scaleway_iam_application.this["this"].id, null)
}

output "iam_policy_id" {
  description = "ID of the sending IAM policy, null without `sending_access`."
  value       = try(scaleway_iam_policy.this["this"].id, null)
}

output "iam_api_key_access_key" {
  description = "Access key of the sending API key, null without `sending_access.api_key`."
  value       = try(scaleway_iam_api_key.this["this"].access_key, null)
}

output "iam_api_key_secret_key" {
  description = "Secret key of the sending API key. Null when it was written to Secret Manager (`secret_id`) or without `sending_access.api_key`; set only with `allow_secret_in_state = true` (DEVIATION(terraform-security))."
  value       = try(scaleway_iam_api_key.this["this"].secret_key, null)
  sensitive   = true
}
