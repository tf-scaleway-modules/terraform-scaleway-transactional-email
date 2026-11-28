# Records created in a Scaleway DNS zone (dns.mode = "records"). The name is relative to the zone
# and TXT data is sent as the domain returns it. No project_id: a record belongs to the project of the
# zone, which the API reads back (passing another project is a perpetual forced replacement, found by
# the real run). Other modes create nothing.
resource "scaleway_domain_record" "this" {
  for_each = var.dns.mode == "records" ? local.dns_records : {}

  dns_zone = var.dns.zone
  name     = local.record_names[each.key]
  type     = each.value.type
  data     = each.value.value
  ttl      = each.value.ttl
  priority = each.value.priority
}
