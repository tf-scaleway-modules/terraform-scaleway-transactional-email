# ==============================================================================
# Domain
# ==============================================================================

# domain_name, project_id and accept_tos are ForceNew; destroy revokes the domain.
resource "scaleway_tem_domain" "this" {
  name       = var.domain_name
  accept_tos = var.accept_tos
  autoconfig = var.dns.mode == "autoconfig"
  project_id = var.project_id
  region     = var.region
}

# The provider ignores a terminal non-"checked" status, so the postcondition asserts it. A failed
# validation stays in state with validated = false and passes again once the DNS is fixed (the next
# refresh reads "checked"), without replacement.
resource "scaleway_tem_domain_validation" "this" {
  for_each = local.validation_timeout > 0 ? toset(["this"]) : toset([])

  domain_id = scaleway_tem_domain.this.id
  region    = scaleway_tem_domain.this.region
  timeout   = local.validation_timeout

  depends_on = [scaleway_domain_record.this]

  lifecycle {
    postcondition {
      condition     = self.validated
      error_message = "Domain validation did not succeed: check the SPF and DKIM records of the domain."
    }
  }
}

# ==============================================================================
# Webhooks and blocked list
# ==============================================================================

resource "scaleway_tem_webhook" "this" {
  for_each = var.webhooks

  domain_id   = scaleway_tem_domain.this.id
  name        = coalesce(each.value.name, each.key)
  event_types = each.value.event_types
  sns_arn     = each.value.sns_arn
  project_id  = var.project_id
  region      = var.region
}

# No update path: any change replaces the entry.
resource "scaleway_tem_blocked_list" "this" {
  for_each = var.blocked_emails

  domain_id  = scaleway_tem_domain.this.id
  email      = each.value.email
  type       = each.value.type
  reason     = each.value.reason
  project_id = var.project_id
  region     = var.region
}

# ==============================================================================
# Sending access (optional)
# ==============================================================================

resource "scaleway_iam_application" "this" {
  for_each = local.sending

  name        = each.value.name
  description = each.value.description
  tags        = var.tags
}

resource "scaleway_iam_policy" "this" {
  for_each = local.sending

  name           = each.value.name
  description    = each.value.description
  tags           = var.tags
  application_id = scaleway_iam_application.this[each.key].id

  # One project, never the organization.
  rule {
    project_ids          = [var.project_id]
    permission_set_names = local.sending_permission_sets
  }
}

resource "scaleway_iam_api_key" "this" {
  for_each = local.sending_api_key

  application_id = scaleway_iam_application.this["this"].id
  description    = each.value.description
  expires_at     = each.value.expires_at

  # Default project of the key; the policy is scoped to the same project.
  default_project_id = var.project_id

  # With secret_id the provider writes the secret key to Secret Manager and does
  # not store it in state (provider source v2.93.0, iam/api_key.go).
  # DEVIATION(terraform-security): without secret_id, secret_key lands in state
  # (sensitive); iam_api_key has no write-only argument. Opt-in through
  # sending_access.api_key.allow_secret_in_state.
  secret_id = each.value.secret_id
}
