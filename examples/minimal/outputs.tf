output "domain_id" {
  description = "The ID of the Transactional Email domain."
  value       = module.transactional_email.domain_id
}

output "dns_records" {
  description = "The DNS records to publish (SPF, DKIM, DMARC) at your DNS provider."
  value       = module.transactional_email.dns_records
}
