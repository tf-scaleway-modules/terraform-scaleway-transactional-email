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
