# Minimal: a sending domain with external DNS. The module writes no DNS: publish the records of the
# `dns_records` output at your DNS provider, then the domain is validated by Scaleway.

variable "domain_name" {
  description = "Sending domain, for example mail.example.com."
  type        = string
}

module "transactional_email" {
  source = "../../"

  domain_name = var.domain_name
  accept_tos  = true # explicit acceptance of the Scaleway Terms of Service
}
