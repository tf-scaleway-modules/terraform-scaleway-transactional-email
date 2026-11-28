output "domain_id" {
  description = "The ID of the Transactional Email domain."
  value       = module.tem.domain_id
}

output "validated" {
  description = "Whether the domain is validated."
  value       = module.tem.validated
}

output "dns_records" {
  description = "The DNS records of the domain."
  value       = module.tem.dns_records
}

output "smtp" {
  description = "SMTP settings."
  value       = module.tem.smtp
}

output "api_key_secret_id" {
  description = "Secret Manager secret holding the sending API key secret."
  value       = scaleway_secret.api_key.id
}

output "iam_api_key_access_key" {
  description = "Access key of the sending API key."
  value       = module.tem.iam_api_key_access_key
}

output "iam_api_key_secret_key" {
  description = "Null: the key secret is in Secret Manager, not in state."
  value       = module.tem.iam_api_key_secret_key
  sensitive   = true
}
