# Unit-test helper: values known only after apply (resource IDs, ARNs, a zone name) reach the module,
# as they do in the examples. A plan must not fail on for_each or on a condition keyed on them.
# Not a usable root: it has no provider block (the test uses a mock provider).

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    scaleway = {
      source  = "scaleway/scaleway"
      version = "~> 2.93"
    }
  }
}

resource "terraform_data" "secret" {
  input = "fr-par/44444444-4444-4444-4444-444444444444"
}

resource "terraform_data" "project" {
  input = "33333333-3333-3333-3333-333333333333"
}

resource "terraform_data" "zone" {
  input = "leminnov.net"
}

resource "terraform_data" "domain" {
  input = "x.tem.tfmod-it.leminnov.net"
}

resource "terraform_data" "topic" {
  input = "arn:scw:sns:fr-par:project-33333333-3333-3333-3333-333333333333:topic"
}

resource "terraform_data" "mailbox" {
  input = "gone@example.com"
}

module "tem" {
  source = "../.."

  project_id  = terraform_data.project.output
  domain_name = terraform_data.domain.output
  accept_tos  = true

  dns = {
    mode         = "records"
    zone         = terraform_data.zone.output
    mx           = true
    dmarc_record = "v=DMARC1; p=reject"
  }

  webhooks = {
    delivery = { event_types = ["email_delivered"], sns_arn = terraform_data.topic.output }
  }

  blocked_emails = {
    bounce = { email = terraform_data.mailbox.output, type = "mailbox_not_found" }
  }

  sending_access = {
    api_key = { secret_id = terraform_data.secret.output, expires_at = "2027-01-31T00:00:00Z" }
  }
}

output "record_keys" {
  value = keys(module.tem.dns_records)
}

output "webhook_keys" {
  value = keys(module.tem.webhook_ids)
}

output "blocked_keys" {
  value = keys(module.tem.blocked_list_ids)
}

output "iam_application_planned" {
  value = module.tem.iam_application_id != null
}
