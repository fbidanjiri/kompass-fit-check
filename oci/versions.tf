terraform {
  required_version = ">= 1.5"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 10.0"
    }
  }
}

# Resource Manager supplies region and auth. Locally, the provider reads ~/.oci/config (or set config_file_profile).
provider "oci" {
  region = var.region
}

# IAM writes (dynamic group, policies) must go to the tenancy's home region.
provider "oci" {
  alias  = "home"
  region = local.home_region
}

data "oci_identity_region_subscriptions" "home" {
  tenancy_id = var.tenancy_ocid
  filter {
    name   = "is_home_region"
    values = [true]
  }
}

locals {
  home_region = data.oci_identity_region_subscriptions.home.region_subscriptions[0].region_name
}
