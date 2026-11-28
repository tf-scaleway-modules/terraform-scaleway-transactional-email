mock_provider "scaleway" {
  mock_resource "scaleway_tem_domain" {
    defaults = {
      id              = "fr-par/11111111-2222-3333-4444-555555555555"
      region          = "fr-par"
      status          = "checked"
      spf_value       = "v=spf1 include:_spf.tem.scaleway.com -all"
      dkim_name       = "aaaa1111-2222-3333-4444-555555555555._domainkey.x.tem.tfmod-it.leminnov.net."
      dkim_config     = "v=DKIM1;h=sha256;k=rsa;p=MIIB"
      dmarc_name      = "_dmarc.x.tem.tfmod-it.leminnov.net."
      dmarc_config    = "v=DMARC1; p=none"
      mx_config       = "blackhole.tem.scaleway.com."
      mx_priority     = 10
      smtp_host       = "smtp.tem.scaleway.com"
      smtp_port       = 587
      smtps_auth_user = "11111111-2222-3333-4444-555555555555"
    }
  }
  mock_resource "scaleway_tem_domain_validation" {
    defaults = {
      validated = true
    }
  }
  mock_resource "scaleway_iam_application" {
    defaults = {
      id = "33333333-2222-3333-4444-555555555555"
    }
  }
  mock_resource "scaleway_iam_api_key" {
    defaults = {
      access_key = "SCWXXXXXXXXXXXXXXXXX"
      secret_key = "00000000-0000-0000-0000-000000000000"
    }
  }
}

variables {
  domain_name = "x.tem.tfmod-it.leminnov.net"
  accept_tos  = true
}

# ------------------------------------------------------------------------------
# Defaults and DNS modes
# ------------------------------------------------------------------------------

run "minimal_external" {
  command = apply

  assert {
    condition = (
      scaleway_tem_domain.this.name == "x.tem.tfmod-it.leminnov.net" &&
      scaleway_tem_domain.this.accept_tos &&
      !scaleway_tem_domain.this.autoconfig &&
      length(scaleway_domain_record.this) == 0 &&
      length(scaleway_tem_domain_validation.this) == 0 &&
      length(scaleway_tem_webhook.this) == 0 &&
      length(scaleway_tem_blocked_list.this) == 0 &&
      length(scaleway_iam_application.this) == 0
    )
    error_message = "Defaults: domain only, external DNS, no validation, no record, no webhook, no blocked entry, no IAM"
  }

  assert {
    condition = (
      output.domain_id == "fr-par/11111111-2222-3333-4444-555555555555" &&
      output.validated == null &&
      toset(keys(output.dns_records)) == toset(["spf", "dkim", "dmarc"]) &&
      output.dns_records["spf"].value == "v=spf1 include:_spf.tem.scaleway.com -all" &&
      output.dns_records["spf"].name == "x.tem.tfmod-it.leminnov.net." &&
      output.dns_records["dkim"].name == "aaaa1111-2222-3333-4444-555555555555._domainkey.x.tem.tfmod-it.leminnov.net." &&
      output.dns_records["dmarc"].value == "v=DMARC1; p=quarantine" &&
      length(output.dns_record_ids) == 0 &&
      output.smtp.host == "smtp.tem.scaleway.com" &&
      output.smtp.auth_user == "11111111-2222-3333-4444-555555555555" &&
      output.iam_application_id == null &&
      output.iam_api_key_secret_key == null
    )
    error_message = "Outputs of the default configuration (DMARC enforcing by default, no secret)"
  }
}

run "records_mode" {
  command = apply

  variables {
    dns = { mode = "records", zone = "leminnov.net", ttl = 600 }
  }

  assert {
    condition = (
      !scaleway_tem_domain.this.autoconfig &&
      toset(keys(scaleway_domain_record.this)) == toset(["spf", "dkim", "dmarc"]) &&
      scaleway_domain_record.this["spf"].dns_zone == "leminnov.net" &&
      scaleway_domain_record.this["spf"].name == "x.tem.tfmod-it" &&
      scaleway_domain_record.this["spf"].type == "TXT" &&
      scaleway_domain_record.this["spf"].ttl == 600 &&
      scaleway_domain_record.this["dkim"].name == "aaaa1111-2222-3333-4444-555555555555._domainkey.x.tem.tfmod-it" &&
      scaleway_domain_record.this["dmarc"].name == "_dmarc.x.tem.tfmod-it" &&
      scaleway_domain_record.this["dmarc"].data == "v=DMARC1; p=quarantine"
    )
    error_message = "Records mode: TXT records in the zone with names relative to it and an enforcing DMARC by default"
  }

  assert {
    condition = (
      length(scaleway_tem_domain_validation.this) == 1 &&
      scaleway_tem_domain_validation.this["this"].timeout == 300 &&
      output.validated == true &&
      length(output.dns_record_ids) == 3
    )
    error_message = "Records mode waits 300 s by default and exposes the record IDs"
  }
}

run "records_mode_mx_and_custom_dmarc" {
  command = apply

  variables {
    dns = {
      mode         = "records"
      zone         = "leminnov.net"
      mx           = true
      dmarc_record = "v=DMARC1; p=reject; rua=mailto:dmarc@example.com"
    }
    validation_timeout = 0
  }

  assert {
    condition = (
      scaleway_domain_record.this["mx"].type == "MX" &&
      scaleway_domain_record.this["mx"].data == "blackhole.tem.scaleway.com." &&
      scaleway_domain_record.this["mx"].priority == 10 &&
      scaleway_domain_record.this["dmarc"].data == "v=DMARC1; p=reject; rua=mailto:dmarc@example.com" &&
      output.dns_records["dmarc"].value == "v=DMARC1; p=reject; rua=mailto:dmarc@example.com" &&
      length(scaleway_tem_domain_validation.this) == 0
    )
    error_message = "MX is opt-in, the custom DMARC replaces the default, validation_timeout = 0 skips the wait"
  }
}

run "records_mode_apex_with_flag" {
  command = plan

  variables {
    domain_name = "leminnov.net"
    dns         = { mode = "records", zone = "leminnov.net", allow_apex = true }
  }

  assert {
    condition     = scaleway_domain_record.this["spf"].name == ""
    error_message = "The apex record has the empty (root) name"
  }
}

run "autoconfig_mode" {
  command = apply

  variables {
    dns = { mode = "autoconfig" }
  }

  # Scaleway writes p=none in autoconfig: the check flags it.
  expect_failures = [check.dmarc_policy]

  assert {
    condition = (
      scaleway_tem_domain.this.autoconfig &&
      length(scaleway_domain_record.this) == 0 &&
      scaleway_tem_domain_validation.this["this"].timeout == 300 &&
      output.dns_records["dmarc"].value == "v=DMARC1; p=none"
    )
    error_message = "Autoconfig: flag set, no record created, validation waits, Scaleway's DMARC value is reported"
  }
}

run "external_without_wait_explicit_zero" {
  command = plan

  variables {
    validation_timeout = 0
  }

  assert {
    condition     = length(scaleway_tem_domain_validation.this) == 0
    error_message = "validation_timeout = 0 never waits"
  }
}

# ------------------------------------------------------------------------------
# Webhooks and blocked list
# ------------------------------------------------------------------------------

run "webhooks_and_blocked_list" {
  command = apply

  variables {
    webhooks = {
      delivery = {
        event_types = ["email_delivered", "email_dropped"]
        sns_arn     = "arn:scw:sns:fr-par:project-11111111-2222-3333-4444-555555555555:topic"
      }
    }
    blocked_emails = {
      bounce = { email = "gone@example.com", type = "mailbox_not_found" }
    }
  }

  assert {
    condition = (
      scaleway_tem_webhook.this["delivery"].name == "delivery" &&
      length(scaleway_tem_webhook.this["delivery"].event_types) == 2 &&
      scaleway_tem_webhook.this["delivery"].domain_id == "fr-par/11111111-2222-3333-4444-555555555555" &&
      scaleway_tem_blocked_list.this["bounce"].reason == "manual_block" &&
      scaleway_tem_blocked_list.this["bounce"].type == "mailbox_not_found" &&
      contains(keys(output.webhook_ids), "delivery") &&
      contains(keys(output.blocked_list_ids), "bounce")
    )
    error_message = "A webhook named after its key and a blocked entry with the default reason, both on the domain"
  }
}

# ------------------------------------------------------------------------------
# Sending access
# ------------------------------------------------------------------------------

run "sending_access_default" {
  command = apply

  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = {}
  }

  assert {
    condition = (
      one(scaleway_iam_policy.this["this"].rule).permission_set_names == toset(["TransactionalEmailEmailSmtpCreate"]) &&
      contains(one(scaleway_iam_policy.this["this"].rule).project_ids, "11111111-2222-3333-4444-555555555555") &&
      length(one(scaleway_iam_policy.this["this"].rule).project_ids) == 1 &&
      length(scaleway_iam_api_key.this) == 0
    )
    error_message = "Default identity: application and project-scoped SMTP policy, no key"
  }

  assert {
    condition     = output.iam_application_id != null
    error_message = "The application ID is output"
  }

  assert {
    condition     = output.iam_api_key_access_key == null
    error_message = "Without api_key there is no access key output"
  }
}

run "sending_access_both_protocols_key_in_secret_manager" {
  command = apply

  variables {
    project_id = "11111111-2222-3333-4444-555555555555"
    sending_access = {
      protocols = ["smtp", "api"]
      api_key = {
        expires_at = "2027-01-01T00:00:00Z"
        secret_id  = "fr-par/22222222-2222-3333-4444-555555555555"
      }
    }
  }

  assert {
    condition = (
      scaleway_iam_policy.this["this"].rule[0].permission_set_names == toset(["TransactionalEmailEmailSmtpCreate", "TransactionalEmailEmailApiCreate"]) &&
      scaleway_iam_api_key.this["this"].secret_id == "fr-par/22222222-2222-3333-4444-555555555555" &&
      scaleway_iam_api_key.this["this"].default_project_id == "11111111-2222-3333-4444-555555555555" &&
      output.iam_api_key_access_key == "SCWXXXXXXXXXXXXXXXXX"
    )
    error_message = "Both permission sets, key bound to the project and written to the Secret Manager secret"
  }
}

run "sending_access_secret_in_state_opt_in" {
  command = apply

  variables {
    project_id = "11111111-2222-3333-4444-555555555555"
    sending_access = {
      api_key = { expires_at = "2027-01-01T00:00:00Z", allow_secret_in_state = true }
    }
  }

  assert {
    condition     = nonsensitive(output.iam_api_key_secret_key) != null
    error_message = "With the opt-in the secret key is exposed (sensitive output)"
  }
}

# ------------------------------------------------------------------------------
# Rejected inputs: one run per validation
# ------------------------------------------------------------------------------

run "reject_project_id" {
  command = plan
  variables { project_id = "my-project" }
  expect_failures = [var.project_id]
}

run "reject_region" {
  command = plan
  variables { region = "nl-ams" }
  expect_failures = [var.region]
}

run "reject_tags" {
  command = plan
  variables { tags = ["purpose"] }
  expect_failures = [var.tags]
}

run "reject_domain_name" {
  command = plan
  variables { domain_name = "Mail.Example.com." }
  expect_failures = [var.domain_name]
}

run "reject_accept_tos" {
  command = plan
  variables { accept_tos = false }
  expect_failures = [var.accept_tos]
}

run "reject_dns_mode" {
  command = plan
  variables { dns = { mode = "manual" } }
  expect_failures = [var.dns]
}

run "reject_records_without_zone" {
  command = plan
  variables { dns = { mode = "records" } }
  expect_failures = [var.dns]
}

run "reject_zone_without_records" {
  command = plan
  variables { dns = { mode = "external", zone = "leminnov.net" } }
  expect_failures = [var.dns]
}

run "reject_domain_outside_zone" {
  command = plan
  variables { dns = { mode = "records", zone = "example.com" } }
  expect_failures = [var.dns]
}

run "reject_ttl" {
  command = plan
  variables { dns = { ttl = 10 } }
  expect_failures = [var.dns]
}

run "reject_autoconfig_with_mx" {
  command = plan
  variables { dns = { mode = "autoconfig", mx = true } }
  expect_failures = [var.dns]
}

run "reject_autoconfig_with_dmarc" {
  command = plan
  variables { dns = { mode = "autoconfig", dmarc_record = "v=DMARC1; p=reject" } }
  expect_failures = [var.dns]
}

run "reject_dmarc_format" {
  command = plan
  variables { dns = { dmarc_record = "p=reject" } }
  expect_failures = [var.dns]
}

run "reject_apex_without_flag" {
  command = plan
  variables {
    domain_name = "leminnov.net"
    dns         = { mode = "records", zone = "leminnov.net" }
  }
  expect_failures = [var.dns]
}

run "reject_apex_flag_outside_records" {
  command = plan
  variables { dns = { allow_apex = true } }
  expect_failures = [var.dns]
}

run "reject_validation_timeout_range" {
  command = plan
  variables { validation_timeout = 7200 }
  expect_failures = [var.validation_timeout]
}

run "reject_validation_wait_with_external" {
  command = plan
  variables { validation_timeout = 600 }
  expect_failures = [var.validation_timeout]
}

run "reject_webhook_key" {
  command = plan
  variables {
    webhooks = { Delivery_Events = { event_types = ["email_delivered"], sns_arn = "arn:scw:sns:topic" } }
  }
  expect_failures = [var.webhooks]
}

run "reject_webhook_empty_event_types" {
  command = plan
  variables {
    webhooks = { delivery = { event_types = [], sns_arn = "arn:scw:sns:topic" } }
  }
  expect_failures = [var.webhooks]
}

run "reject_webhook_unknown_event_type" {
  command = plan
  variables {
    webhooks = { delivery = { event_types = ["unknown_type"], sns_arn = "arn:scw:sns:topic" } }
  }
  expect_failures = [var.webhooks]
}

run "reject_webhook_arn_length" {
  command = plan
  variables {
    webhooks = { delivery = { event_types = ["email_delivered"], sns_arn = "a" } }
  }
  expect_failures = [var.webhooks]
}

run "reject_blocked_email" {
  command = plan
  variables {
    blocked_emails = { bounce = { email = "not-an-email", type = "mailbox_full" } }
  }
  expect_failures = [var.blocked_emails]
}

run "reject_blocked_type" {
  command = plan
  variables {
    blocked_emails = { bounce = { email = "gone@example.com", type = "spam" } }
  }
  expect_failures = [var.blocked_emails]
}

run "reject_sending_access_without_project" {
  command = plan
  variables { sending_access = {} }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_name" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { name = "" }
  }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_protocols" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { protocols = ["imap"] }
  }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_duplicate_protocols" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { protocols = ["smtp", "smtp"] }
  }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_expiry" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { api_key = { expires_at = "next year", allow_secret_in_state = true } }
  }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_secret_id" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { api_key = { secret_id = "my-secret" } }
  }
  expect_failures = [var.sending_access]
}

run "reject_sending_access_key_without_opt_in" {
  command = plan
  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { api_key = {} }
  }
  expect_failures = [var.sending_access]
}

# ------------------------------------------------------------------------------
# Postcondition and checks
# ------------------------------------------------------------------------------

run "validation_postcondition" {
  command = plan

  variables {
    dns = { mode = "records", zone = "leminnov.net" }
  }

  override_resource {
    target = scaleway_tem_domain_validation.this["this"]
    values = { validated = false }
  }

  expect_failures = [scaleway_tem_domain_validation.this]
}

run "check_domain_validated" {
  command = apply

  override_resource {
    target = scaleway_tem_domain.this
    values = { status = "unchecked" }
  }

  expect_failures = [check.domain_validated]
}

run "check_dmarc_policy_explicit_none" {
  command = plan

  variables {
    dns = { dmarc_record = "v=DMARC1; p=none" }
  }

  expect_failures = [check.dmarc_policy]
}

run "check_dmarc_policy_autoconfig_none" {
  command = apply

  variables {
    dns = { mode = "autoconfig" }
  }

  expect_failures = [check.dmarc_policy]
}

run "check_api_key_expiry" {
  command = plan

  variables {
    project_id     = "11111111-2222-3333-4444-555555555555"
    sending_access = { api_key = { secret_id = "22222222-2222-3333-4444-555555555555" } }
  }

  expect_failures = [check.api_key_expiry]
}

run "no_check_raised" {
  command = apply

  variables {
    dns        = { mode = "records", zone = "leminnov.net", dmarc_record = "v=DMARC1; p=reject" }
    project_id = "11111111-2222-3333-4444-555555555555"
    sending_access = {
      api_key = { expires_at = "2027-01-01T00:00:00Z", secret_id = "22222222-2222-3333-4444-555555555555" }
    }
  }

  assert {
    condition     = scaleway_tem_domain.this.status == "checked"
    error_message = "A clean configuration raises no check"
  }
}

# ------------------------------------------------------------------------------
# Values known only after apply (regression: for_each keyed on an unknown value)
# ------------------------------------------------------------------------------

run "plans_with_values_unknown_until_apply" {
  command = plan

  module {
    source = "./tests/unknown"
  }

  assert {
    condition     = length(output.record_keys) == 4 && length(output.webhook_keys) == 1 && length(output.blocked_keys) == 1
    error_message = "records, webhook and blocked entry are planned with an unknown secret ID, project, zone, domain, topic ARN and mailbox"
  }
}
