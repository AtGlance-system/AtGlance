# AtGlance Google Cloud Connect (console 4.0.0+): the same read-only access as
# atglance-gcp-onboard.sh, as Terraform.
#
#   terraform init
#   terraform apply -var host_project=my-project -var scope=organizations/123456789012 \
#     -var jwks_b64=... -var issuer=https://...        (both from the console wizard)
#
# Creates the service account atglance-reader, grants roles/cloudasset.viewer and roles/browser on
# the scope (organization, folder or project), and the workload identity pool and provider that
# trust the console's key. Optional: BigQuery read access to the billing export dataset.

terraform {
  required_providers {
    google = { source = "hashicorp/google", version = ">= 5.0" }
  }
}

variable "security_scanning" {
  type        = bool
  default     = false
  description = "Also grant roles/iam.securityReviewer and roles/viewer (read-only) on the scope, for the console's security scanner."
}

variable "host_project" {
  type        = string
  description = "Project of the service account and the identity pool."
}

variable "scope" {
  type        = string
  description = "organizations/<id>, folders/<id> or projects/<id>."
  validation {
    condition     = can(regex("^(organizations|folders|projects)/[a-z0-9-]+$", var.scope))
    error_message = "scope is organizations/<id>, folders/<id> or projects/<id>."
  }
}

variable "jwks_b64" {
  type        = string
  default     = ""
  description = "The console's public key set (base64), from the wizard. Empty: no workload identity."
}

variable "issuer" {
  type        = string
  default     = ""
  description = "The console's issuer URL, from the wizard."
}

variable "metadata_sa" {
  type        = string
  default     = ""
  description = "An attached service account the console runs as (it may then impersonate the reader)."
}

variable "billing_project" {
  type    = string
  default = ""
}

variable "billing_dataset" {
  type    = string
  default = ""
}

provider "google" {
  project = var.host_project
}

locals {
  roles      = concat(["roles/cloudasset.viewer", "roles/browser"], var.security_scanning ? ["roles/iam.securityReviewer", "roles/viewer"] : [])
  scope_type = split("/", var.scope)[0]
  scope_id   = split("/", var.scope)[1]
  services = concat(
    ["cloudasset.googleapis.com", "cloudresourcemanager.googleapis.com", "iam.googleapis.com", "iamcredentials.googleapis.com", "sts.googleapis.com", "cloudbilling.googleapis.com"],
    var.billing_project != "" ? ["bigquery.googleapis.com"] : [],
  )
}

data "google_project" "host" {
  project_id = var.host_project
}

resource "google_project_service" "apis" {
  for_each           = toset(local.services)
  project            = var.host_project
  service            = each.value
  disable_on_destroy = false
}

resource "google_service_account" "reader" {
  project      = var.host_project
  account_id   = "atglance-reader"
  display_name = "AtGlance Cloud Connect (read-only)"
  depends_on   = [google_project_service.apis]
}

resource "google_organization_iam_member" "reader" {
  for_each = local.scope_type == "organizations" ? toset(local.roles) : []
  org_id   = local.scope_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.reader.email}"
}

resource "google_folder_iam_member" "reader" {
  for_each = local.scope_type == "folders" ? toset(local.roles) : []
  folder   = var.scope
  role     = each.value
  member   = "serviceAccount:${google_service_account.reader.email}"
}

resource "google_project_iam_member" "reader" {
  for_each = local.scope_type == "projects" ? toset(local.roles) : []
  project  = local.scope_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.reader.email}"
}

resource "google_iam_workload_identity_pool" "atglance" {
  count                     = var.jwks_b64 != "" ? 1 : 0
  project                   = var.host_project
  workload_identity_pool_id = "atglance"
  display_name              = "AtGlance"
  depends_on                = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "console" {
  count                              = var.jwks_b64 != "" ? 1 : 0
  project                            = var.host_project
  workload_identity_pool_id          = google_iam_workload_identity_pool.atglance[0].workload_identity_pool_id
  workload_identity_pool_provider_id = "atglance-console"
  attribute_mapping                  = { "google.subject" = "assertion.sub" }
  attribute_condition                = "assertion.sub=='atglance-console'"
  oidc {
    issuer_uri = var.issuer
    jwks_json  = base64decode(var.jwks_b64)
  }
}

resource "google_service_account_iam_member" "workload_identity" {
  count              = var.jwks_b64 != "" ? 1 : 0
  service_account_id = google_service_account.reader.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/projects/${data.google_project.host.number}/locations/global/workloadIdentityPools/atglance/subject/atglance-console"
}

resource "google_service_account_iam_member" "metadata" {
  count              = var.metadata_sa != "" ? 1 : 0
  service_account_id = google_service_account.reader.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${var.metadata_sa}"
}

resource "google_project_iam_member" "billing_jobs" {
  count   = var.billing_project != "" ? 1 : 0
  project = var.billing_project
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.reader.email}"
}

resource "google_bigquery_dataset_iam_member" "billing_data" {
  count      = var.billing_project != "" && var.billing_dataset != "" ? 1 : 0
  project    = var.billing_project
  dataset_id = var.billing_dataset
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.reader.email}"
}

output "MODE" {
  value = trimsuffix(local.scope_type, "s")
}

output "SCOPE" {
  value = var.scope
}

output "SA_EMAIL" {
  value = google_service_account.reader.email
}

output "WIF_AUDIENCE" {
  value = var.jwks_b64 != "" ? "//iam.googleapis.com/projects/${data.google_project.host.number}/locations/global/workloadIdentityPools/atglance/providers/atglance-console" : ""
}
