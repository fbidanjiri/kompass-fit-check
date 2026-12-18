# tenancy_ocid, region and compartment_ocid are filled in automatically by OCI Resource Manager.
variable "tenancy_ocid" {
  type = string
}

variable "region" {
  type        = string
  description = "e.g. us-ashburn-1"
}

variable "compartment_ocid" {
  type        = string
  description = "Compartment every resource is created in."
}

variable "name_prefix" {
  type    = string
  default = "kompass-fit-check"
}

variable "function_image" {
  type        = string
  description = "OCIR image built from oci/function, e.g. iad.ocir.io/<namespace>/kompass-fit-check/submissions:1.0.0"
}

variable "to_emails" {
  type    = list(string)
  default = ["farshad.bidanjiri@zesty.co", "ed.villalobos@zesty.co", "alexander.bashev@zesty.co"]
}

variable "sender_email" {
  type    = string
  default = "fit-check@sales-sandbox.zesty.co"
}

variable "dkim_selector" {
  type        = string
  description = "DKIM selector for the sender domain. Must differ from any selector already used on the domain (SES uses its own)."
  default     = "kompass-fit-check-202612"
}

variable "page_object_key" {
  type    = string
  default = "kompass-fit-check-78f701d1.html"
}

variable "site_file" {
  type        = string
  description = "The shared page. Its API_URL is rewritten to this deployment's endpoint at upload time."
  default     = "../site/kompass-fit-check-78f701d1.html"
}

variable "path_prefix" {
  type    = string
  default = "/fit-check"
}

variable "page_par_expires" {
  type        = string
  description = "Expiry of the pre-authenticated request API Gateway uses to read the page. Renew before this date."
  default     = "2031-01-01T00:00:00Z"
}

variable "vcn_cidr" {
  type    = string
  default = "10.40.0.0/16"
}

variable "create_functions_service_policy" {
  type        = bool
  description = "Tenancy-level policy letting the Functions service pull images and use the VCN. Turn off if your tenancy already has it."
  default     = true
}
