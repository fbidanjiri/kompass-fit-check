output "page_url" {
  value = local.page_url
}

output "api_endpoint" {
  value = local.api_url
}

output "bucket_name" {
  value = oci_objectstorage_bucket.site.name
}

output "table_name" {
  value = oci_nosql_table.submissions.name
}

output "dkim_cname" {
  description = "Add this CNAME to the sender domain's DNS (Route 53 zone for sales-sandbox.zesty.co)."
  value = {
    name  = oci_email_dkim.sender.dns_subdomain_name
    value = oci_email_dkim.sender.cname_record_value
  }
}
