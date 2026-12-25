# AtGlance AWS Cloud Connect (console 4.0.0+): the same as atglance-aws-onboard.sh, for Terraform.
#
# Apply it in the management account (organization mode) or in one account (per_account = true).
# Read-only: AtGlanceReader gets ViewOnlyAccess plus a few Describe/List calls (and SecurityAudit
# with security_scanning = true); AtGlanceHub can list
# the Organization, read costs and assume AtGlanceReader. Resource Explorer in other regions of this
# account and in member accounts comes from the CloudFormation StackSets declared below (organization
# mode) or from resource-explorer.yaml per region (per_account mode).
#
# Put hub-role.yaml, member-role.yaml, resource-explorer.yaml and data-export.yaml next to this file.
#
#   terraform init && terraform apply -var external_id=... -var console_principal=arn:aws:iam::...

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 5.60" }
  }
}

variable "external_id" {
  type      = string
  sensitive = true
  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@:/_-]{16,128}$", var.external_id))
    error_message = "Copy the External ID from the console wizard (16 to 128 characters)."
  }
}

variable "console_principal" {
  type        = string
  description = "ARN of the console's AWS identity (instance or task role, Roles Anywhere role, or IAM user)."
}

variable "per_account" {
  type    = bool
  default = false
}

variable "regions" {
  type        = list(string)
  default     = []
  description = "Regions for the Resource Explorer StackSet (default: the aggregator region only)."
}

variable "enable_cur" {
  type    = bool
  default = true
}

variable "cur_bucket" {
  type    = string
  default = ""
}

variable "security_scanning" {
  type        = bool
  default     = false
  description = "Attach the AWS managed SecurityAudit policy (read-only) to AtGlanceReader, for the console's security scanner."
}

provider "aws" {}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

data "aws_caller_identity" "me" {}
data "aws_partition" "p" {}
data "aws_region" "here" {}
data "aws_organizations_organization" "org" {
  count = var.per_account ? 0 : 1
}

locals {
  partition    = data.aws_partition.p.partition
  account      = data.aws_caller_identity.me.account_id
  aggregator   = data.aws_region.here.name
  regions      = distinct(concat(var.regions, [local.aggregator]))
  hub_arn      = "arn:${local.partition}:iam::${local.account}:role/AtGlanceHub"
  reader_trust = var.per_account ? var.console_principal : local.hub_arn
  bucket       = var.cur_bucket != "" ? var.cur_bucket : "atglance-cur-${local.account}"
  # The .yaml templates next to this file (console download) or in ../cloudformation (repository).
  tpl_dir     = fileexists("${path.module}/member-role.yaml") ? path.module : "${path.module}/../cloudformation"
  member_role = file("${local.tpl_dir}/member-role.yaml")
  re_template = file("${local.tpl_dir}/resource-explorer.yaml")
}

# --- AtGlanceHub (organization mode) ------------------------------------------------------------
resource "aws_iam_role" "hub" {
  count                = var.per_account ? 0 : 1
  name                 = "AtGlanceHub"
  description          = "AtGlance Cloud Connect (read-only). Assumed by the AtGlance console."
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.console_principal }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "sts:ExternalId" = var.external_id } }
    }]
  })
}

resource "aws_iam_role_policy" "hub" {
  count = var.per_account ? 0 : 1
  name  = "AtGlanceHubReadOnly"
  role  = aws_iam_role.hub[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "Organization"
        Effect   = "Allow"
        Action   = ["organizations:DescribeOrganization", "organizations:DescribeOrganizationalUnit", "organizations:DescribeAccount", "organizations:ListAccounts", "organizations:ListParents", "organizations:ListRoots"]
        Resource = "*"
      },
      { Sid = "MemberAccounts", Effect = "Allow", Action = "sts:AssumeRole", Resource = "arn:${local.partition}:iam::*:role/AtGlanceReader" },
      {
        Sid      = "Costs"
        Effect   = "Allow"
        Action   = ["ce:GetCostAndUsage", "ce:GetCostAndUsageWithResources", "pricing:GetProducts", "bcm-data-exports:GetExport", "bcm-data-exports:ListExports"]
        Resource = "*"
      },
      {
        Sid      = "Identity"
        Effect   = "Allow"
        Action   = ["ec2:DescribeRegions", "resource-explorer-2:GetIndex", "resource-explorer-2:ListViews", "resource-explorer-2:GetView", "resource-explorer-2:ListResources"]
        Resource = "*"
      },
      ], var.enable_cur ? [{
        Sid      = "CostExport"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetObject"]
        Resource = ["arn:${local.partition}:s3:::${local.bucket}", "arn:${local.partition}:s3:::${local.bucket}/*"]
    }] : [])
  })
}

# --- AtGlanceReader in this account (StackSets never deploy to the management account) -----------
resource "aws_cloudformation_stack" "reader" {
  name          = "AtGlanceReader"
  template_body = local.member_role
  capabilities  = ["CAPABILITY_NAMED_IAM"]
  # In one account there is no AtGlanceHub: AtGlanceReader reads the costs too.
  parameters = merge({
    ExternalId       = var.external_id
    TrustedPrincipal = local.reader_trust
    SecurityScanning = var.security_scanning ? "true" : "false"
    }, var.per_account ? {
    SingleAccount = "true"
    CurBucket     = var.enable_cur ? local.bucket : ""
  } : {})
  depends_on = [aws_iam_role.hub]
}

# --- Resource Explorer in this account's aggregator region --------------------------------------
resource "aws_cloudformation_stack" "resource_explorer" {
  name          = "AtGlanceResourceExplorer"
  template_body = local.re_template
  parameters    = { AggregatorRegion = local.aggregator }
}

# --- Member accounts (organization mode) --------------------------------------------------------
resource "aws_cloudformation_stack_set" "reader" {
  count            = var.per_account ? 0 : 1
  name             = "AtGlanceReader"
  permission_model = "SERVICE_MANAGED"
  capabilities     = ["CAPABILITY_NAMED_IAM"]
  template_body    = local.member_role
  parameters = {
    ExternalId       = var.external_id
    TrustedPrincipal = local.reader_trust
    SecurityScanning = var.security_scanning ? "true" : "false"
  }
  auto_deployment {
    enabled                          = true
    retain_stacks_on_account_removal = false
  }
  lifecycle { ignore_changes = [administration_role_arn] }
}

resource "aws_cloudformation_stack_set_instance" "reader" {
  count          = var.per_account ? 0 : 1
  stack_set_name = aws_cloudformation_stack_set.reader[0].name
  region         = local.aggregator
  deployment_targets {
    organizational_unit_ids = [data.aws_organizations_organization.org[0].roots[0].id]
  }
  operation_preferences {
    failure_tolerance_count = 100
    max_concurrent_count    = 10
  }
}

resource "aws_cloudformation_stack_set" "resource_explorer" {
  count            = var.per_account ? 0 : 1
  name             = "AtGlanceResourceExplorer"
  permission_model = "SERVICE_MANAGED"
  template_body    = local.re_template
  parameters       = { AggregatorRegion = local.aggregator }
  auto_deployment {
    enabled                          = true
    retain_stacks_on_account_removal = false
  }
  lifecycle { ignore_changes = [administration_role_arn] }
}

resource "aws_cloudformation_stack_set_instance" "resource_explorer" {
  for_each       = var.per_account ? toset([]) : toset(local.regions)
  stack_set_name = aws_cloudformation_stack_set.resource_explorer[0].name
  region         = each.value
  deployment_targets {
    organizational_unit_ids = [data.aws_organizations_organization.org[0].roots[0].id]
  }
  operation_preferences {
    failure_tolerance_count = 100
    max_concurrent_count    = 10
  }
}

# --- Cost export (CUR 2.0, CSV GZIP, daily, with resource IDs) ----------------------------------
resource "aws_cloudformation_stack" "data_export" {
  count         = var.enable_cur ? 1 : 0
  provider      = aws.us_east_1
  name          = "AtGlanceDataExport"
  template_body = file("${local.tpl_dir}/data-export.yaml")
  parameters    = { BucketName = local.bucket }
}

output "values_for_the_console" {
  value = {
    MODE              = var.per_account ? "account" : "organization"
    ORG_ID            = var.per_account ? null : data.aws_organizations_organization.org[0].id
    ACCOUNT_ID        = local.account
    HUB_ROLE_ARN      = var.per_account ? null : local.hub_arn
    READER_ROLE_ARN   = var.per_account ? "arn:${local.partition}:iam::${local.account}:role/AtGlanceReader" : null
    AGGREGATOR_REGION = local.aggregator
    CUR_BUCKET        = var.enable_cur ? local.bucket : null
    CUR_PREFIX        = var.enable_cur ? "atglance" : null
    CUR_EXPORT        = var.enable_cur ? "atglance-cur" : null
  }
}
