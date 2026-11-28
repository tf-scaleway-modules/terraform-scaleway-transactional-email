# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              VERSION CONSTRAINTS                             ║
# ║                                                                              ║
# ║  Terraform/OpenTofu and provider version requirements.                       ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

terraform {
  required_version = ">= 1.11.0" # OpenTofu/Terraform 1.11+ (family floor)

  required_providers {
    scaleway = {
      source  = "scaleway/scaleway"
      version = "~> 2.93" # verified source version; iam_api_key.secret_id needs 2.88.0
    }
  }
}
