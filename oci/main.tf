# Kompass fit check on OCI - same shape as aws/template.yaml:
#   page:        Object Storage (private) -> API Gateway GET route via a read-only pre-authenticated request
#   submissions: API Gateway POST /submissions -> Functions -> NoSQL + Email Delivery (HTTPS submit)

locals {
  c             = var.compartment_ocid
  sender_domain = split("@", var.sender_email)[1]
  api_url       = "https://${oci_apigateway_gateway.gw.hostname}${var.path_prefix}/submissions"
  page_url      = "https://${oci_apigateway_gateway.gw.hostname}${var.path_prefix}/${var.page_object_key}"
  # Same page as AWS; only the submission endpoint differs.
  page = replace(file("${path.module}/${var.site_file}"), "/const API_URL = \"[^\"]*\";/", "const API_URL = \"${local.api_url}\";")
}

# Namespace is tenancy-wide.
data "oci_objectstorage_namespace" "ns" {}

data "oci_core_services" "all" {
  filter {
    name   = "name"
    values = ["All .* Services In Oracle Services Network"]
    regex  = true
  }
}

# ---------- Network: public subnet for the gateway, private subnet for the function ----------

resource "oci_core_vcn" "vcn" {
  compartment_id = local.c
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "${var.name_prefix}-vcn"
  dns_label      = "kfc"
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-igw"
}

resource "oci_core_nat_gateway" "nat" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-nat"
}

resource "oci_core_service_gateway" "sgw" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-sgw"
  services {
    service_id = data.oci_core_services.all.services[0].id
  }
}

resource "oci_core_route_table" "public" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-public-rt"
  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.igw.id
  }
}

resource "oci_core_route_table" "private" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-private-rt"
  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_nat_gateway.nat.id
  }
  route_rules {
    destination       = data.oci_core_services.all.services[0].cidr_block
    destination_type  = "SERVICE_CIDR_BLOCK"
    network_entity_id = oci_core_service_gateway.sgw.id
  }
}

resource "oci_core_security_list" "public" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-public-sl"
  ingress_security_rules {
    protocol = "6"
    source   = "0.0.0.0/0"
    tcp_options {
      min = 443
      max = 443
    }
  }
  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
}

resource "oci_core_security_list" "private" {
  compartment_id = local.c
  vcn_id         = oci_core_vcn.vcn.id
  display_name   = "${var.name_prefix}-private-sl"
  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
}

resource "oci_core_subnet" "public" {
  compartment_id    = local.c
  vcn_id            = oci_core_vcn.vcn.id
  cidr_block        = cidrsubnet(var.vcn_cidr, 8, 0)
  display_name      = "${var.name_prefix}-public"
  dns_label         = "pub"
  route_table_id    = oci_core_route_table.public.id
  security_list_ids = [oci_core_security_list.public.id]
}

resource "oci_core_subnet" "private" {
  compartment_id             = local.c
  vcn_id                     = oci_core_vcn.vcn.id
  cidr_block                 = cidrsubnet(var.vcn_cidr, 8, 1)
  display_name               = "${var.name_prefix}-private"
  dns_label                  = "priv"
  prohibit_public_ip_on_vnic = true
  route_table_id             = oci_core_route_table.private.id
  security_list_ids          = [oci_core_security_list.private.id]
}

# ---------- Page hosting ----------

resource "oci_objectstorage_bucket" "site" {
  compartment_id = local.c
  namespace      = data.oci_objectstorage_namespace.ns.namespace
  name           = "${var.name_prefix}-site"
  access_type    = "NoPublicAccess"
}

resource "oci_objectstorage_object" "page" {
  namespace     = data.oci_objectstorage_namespace.ns.namespace
  bucket        = oci_objectstorage_bucket.site.name
  object        = var.page_object_key
  content       = local.page
  content_type  = "text/html; charset=utf-8"
  cache_control = "no-cache"

  lifecycle {
    precondition {
      condition     = strcontains(local.page, "const API_URL = \"${local.api_url}\";")
      error_message = "Couldn't find `const API_URL = \"...\";` in the site file to point it at this deployment."
    }
  }
}

# Read-only link to the one page object; API Gateway serves it. Survives re-uploads of the same key.
resource "oci_objectstorage_preauthrequest" "page" {
  namespace    = data.oci_objectstorage_namespace.ns.namespace
  bucket       = oci_objectstorage_bucket.site.name
  name         = "${var.name_prefix}-page"
  access_type  = "ObjectRead"
  object_name  = var.page_object_key
  time_expires = var.page_par_expires
}

# ---------- Storage and email ----------

resource "oci_nosql_table" "submissions" {
  compartment_id = local.c
  name           = "kompass_fit_check_submissions"
  ddl_statement  = "CREATE TABLE IF NOT EXISTS kompass_fit_check_submissions (submissionId STRING, submittedAt STRING, companyName STRING, doc JSON, PRIMARY KEY(submissionId))"
  table_limits {
    capacity_mode      = "ON_DEMAND"
    max_storage_in_gbs = 1
    max_read_units     = 0
    max_write_units    = 0
  }
}

# Email domain with DKIM so mail passes zesty.co DMARC, as on AWS. Add the DKIM CNAME from the outputs to Route 53.
resource "oci_email_email_domain" "sender" {
  compartment_id = local.c
  name           = local.sender_domain
}

resource "oci_email_dkim" "sender" {
  email_domain_id = oci_email_email_domain.sender.id
  name            = var.dkim_selector
}

resource "oci_email_sender" "sender" {
  compartment_id = local.c
  email_address  = var.sender_email
}

# ---------- Function ----------

resource "oci_logging_log_group" "fn" {
  compartment_id = local.c
  display_name   = "${var.name_prefix}-logs"
}

resource "oci_functions_application" "app" {
  compartment_id = local.c
  display_name   = var.name_prefix
  subnet_ids     = [oci_core_subnet.private.id]
  config = {
    COMPARTMENT_ID = local.c
    TABLE_ID       = oci_nosql_table.submissions.id
    FROM_EMAIL     = var.sender_email
    TO_EMAILS      = join(",", var.to_emails)
  }
}

resource "oci_logging_log" "fn_invoke" {
  display_name       = "${var.name_prefix}-invoke"
  log_group_id       = oci_logging_log_group.fn.id
  log_type           = "SERVICE"
  is_enabled         = true
  retention_duration = 30
  configuration {
    compartment_id = local.c
    source {
      category    = "invoke"
      resource    = oci_functions_application.app.id
      service     = "functions"
      source_type = "OCISERVICE"
    }
  }
}

resource "oci_functions_function" "submissions" {
  application_id     = oci_functions_application.app.id
  display_name       = "submissions"
  memory_in_mbs      = 256
  timeout_in_seconds = 30
  source_details {
    source_type = "CONTAINER_IMAGE"
    image       = var.function_image
  }
}

# ---------- API Gateway ----------

resource "oci_apigateway_gateway" "gw" {
  compartment_id = local.c
  endpoint_type  = "PUBLIC"
  subnet_id      = oci_core_subnet.public.id
  display_name   = "${var.name_prefix}-gw"
}

resource "oci_apigateway_deployment" "site" {
  compartment_id = local.c
  gateway_id     = oci_apigateway_gateway.gw.id
  path_prefix    = var.path_prefix
  display_name   = var.name_prefix

  specification {
    request_policies {
      cors {
        allowed_origins = ["*"]
        allowed_methods = ["POST", "OPTIONS"]
        allowed_headers = ["Content-Type"]
      }
    }

    routes {
      path    = "/${var.page_object_key}"
      methods = ["GET", "HEAD"]
      backend {
        type = "HTTP_BACKEND"
        url  = oci_objectstorage_preauthrequest.page.full_path
      }
    }

    routes {
      path    = "/submissions"
      methods = ["POST"]
      backend {
        type        = "ORACLE_FUNCTIONS_BACKEND"
        function_id = oci_functions_function.submissions.id
      }
    }
  }

  depends_on = [oci_identity_policy.app, oci_objectstorage_object.page]
}

# ---------- IAM ----------

# Only this function (resource principal) gets the data/email permissions.
resource "oci_identity_dynamic_group" "fn" {
  provider       = oci.home
  compartment_id = var.tenancy_ocid
  name           = "${var.name_prefix}-fn"
  description    = "Kompass fit check submissions function"
  matching_rule  = "ALL {resource.type = 'fnfunc', resource.id = '${oci_functions_function.submissions.id}'}"
}

resource "oci_identity_policy" "app" {
  provider       = oci.home
  compartment_id = local.c
  name           = "${var.name_prefix}-app"
  description    = "Kompass fit check: function writes NoSQL rows and sends email; API Gateway invokes the function"
  statements = [
    "Allow dynamic-group ${oci_identity_dynamic_group.fn.name} to use nosql-rows in compartment id ${local.c}",
    "Allow dynamic-group ${oci_identity_dynamic_group.fn.name} to use email-family in compartment id ${local.c}",
    "Allow any-user to use functions-family in compartment id ${local.c} where ALL {request.principal.type = 'ApiGateway', request.resource.compartment.id = '${local.c}'}",
  ]
}

resource "oci_identity_policy" "faas" {
  provider       = oci.home
  count          = var.create_functions_service_policy ? 1 : 0
  compartment_id = var.tenancy_ocid
  name           = "${var.name_prefix}-faas"
  description    = "Functions service: pull images from OCIR and attach to the VCN"
  statements = [
    "Allow service faas to read repos in tenancy",
    "Allow service faas to use virtual-network-family in compartment id ${local.c}",
  ]
}
