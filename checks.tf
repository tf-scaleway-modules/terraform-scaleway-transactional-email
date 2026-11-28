# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                  CHECKS                                      ║
# ║                                                                              ║
# ║  Warnings for legal but risky situations. They never block the plan.         ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

check "domain_validated" {
  assert {
    condition     = scaleway_tem_domain.this.status == "checked"
    error_message = "The domain is not validated yet: publish the SPF and DKIM records (output dns_records) and wait for Scaleway to check them. Sending is refused until the status is checked."
  }
}

check "dmarc_policy" {
  assert {
    condition     = !can(regex("(^|;)\\s*p=none", local.dmarc_value))
    error_message = "The DMARC policy is none: it only monitors and does not protect the domain from spoofing. Set dns.dmarc_record with p=quarantine or p=reject."
  }
}

check "api_key_expiry" {
  assert {
    condition     = try(var.sending_access.api_key.description, null) == null || try(var.sending_access.api_key.expires_at, null) != null
    error_message = "The sending API key never expires: set sending_access.api_key.expires_at and rotate the key."
  }
}
