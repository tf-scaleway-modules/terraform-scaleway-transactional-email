locals {
  # 300 s when the module or Scaleway controls the DNS, no wait with external DNS.
  validation_timeout = var.validation_timeout != null ? var.validation_timeout : (var.dns.mode == "external" ? 0 : 300)

  # Review B2: Scaleway writes p=none (monitoring only); the module default enforces.
  # With autoconfig Scaleway writes the record, so its own value is reported.
  dmarc_value = var.dns.dmarc_record != null ? var.dns.dmarc_record : (
    var.dns.mode == "autoconfig" ? scaleway_tem_domain.this.dmarc_config : "v=DMARC1; p=quarantine"
  )

  # The records of the domain, the same set in every mode. Names are fully qualified (trailing dot).
  dns_records = merge(
    {
      spf = {
        name     = "${var.domain_name}."
        type     = "TXT"
        value    = scaleway_tem_domain.this.spf_value
        priority = null
        ttl      = var.dns.ttl
      }
      dkim = {
        name     = scaleway_tem_domain.this.dkim_name
        type     = "TXT"
        value    = scaleway_tem_domain.this.dkim_config
        priority = null
        ttl      = var.dns.ttl
      }
      dmarc = {
        name     = scaleway_tem_domain.this.dmarc_name
        type     = "TXT"
        value    = local.dmarc_value
        priority = null
        ttl      = var.dns.ttl
      }
    },
    var.dns.mx ? {
      mx = {
        name     = "${var.domain_name}."
        type     = "MX"
        value    = scaleway_tem_domain.this.mx_config
        priority = scaleway_tem_domain.this.mx_priority
        ttl      = var.dns.ttl
      }
    } : {}
  )

  # Names relative to the zone, as the DNS API reads them back: no trailing dot, no zone suffix,
  # empty for the zone itself.
  record_names = {
    for k, r in local.dns_records : k => (
      var.dns.zone == null ? trimsuffix(r.name, ".") : (
        trimsuffix(r.name, ".") == var.dns.zone ? "" : trimsuffix(trimsuffix(r.name, "."), ".${var.dns.zone}")
      )
    )
  }

  sending = var.sending_access == null ? {} : { this = var.sending_access }
  # description has a default, so it is known whenever api_key is set; comparing api_key itself to
  # null is unknown when one of its attributes (secret_id) is only known after apply.
  sending_api_key = try(var.sending_access.api_key.description, null) == null ? {} : { this = var.sending_access.api_key }
  sending_permission_sets = var.sending_access == null ? [] : concat(
    contains(var.sending_access.protocols, "smtp") ? ["TransactionalEmailEmailSmtpCreate"] : [],
    contains(var.sending_access.protocols, "api") ? ["TransactionalEmailEmailApiCreate"] : [],
  )
}
