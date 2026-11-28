# Integration fixture: applies the module to a real Scaleway account. Run by run.sh, never by
# `tofu test`. The domain lives under tfmod-it.leminnov.net, the only DNS the run may write; run.sh
# aborts before any apply unless every record change is under that label and carries this run's name.
# No email is sent and no recipient exists. No blocked entry: custom blocklists need the billed scale offer.

module "tem" {
  source = "../.."

  project_id  = var.project_id
  domain_name = "${var.name}.tem.tfmod-it.leminnov.net"
  accept_tos  = true

  dns                = { mode = "records", zone = "leminnov.net", ttl = 300 }
  validation_timeout = 600
}
