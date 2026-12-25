# AtGlance Azure Cloud Connect: read-only role assignments with Terraform (azurerm 3.x or 4.x).
#
# Assigns Reader and Cost Management Reader, and Security Reader with security_scanning = true (no write access) to principal_id: the object ID of the
# AtGlance service principal or of the console's managed identity. Choose where with scope:
#
#   root           (default) the Tenant Root Management Group: every subscription, also later ones.
#                  You need Owner or User Access Administrator there (see "403" below).
#   management_group  one management group (management_group_id): its subscriptions, also later ones.
#   subscriptions  subscription_ids, or every enabled subscription you can see when it is empty.
#                  Subscriptions created later need another apply.
#
#   terraform init
#   terraform apply -var tenant_id=<tenant-id> -var principal_id=<object-id>
#   terraform apply -var tenant_id=<tenant-id> -var principal_id=<object-id> -var scope=subscriptions
#   terraform apply -var tenant_id=<tenant-id> -var principal_id=<object-id> -var scope=subscriptions \
#     -var 'subscription_ids=["<sub-1>","<sub-2>"]'
#   terraform apply -var tenant_id=<tenant-id> -var principal_id=<object-id> -var scope=management_group \
#     -var management_group_id=<group-id>
#
# 403 AuthorizationFailed on Microsoft.Authorization/roleAssignments/write: the account running
# Terraform may not assign roles at that scope. Either:
#   - use -var scope=subscriptions (needs Owner or User Access Administrator on each subscription), or
#   - as a Global Administrator, give yourself User Access Administrator at the root: Microsoft Entra ID >
#     Properties > Access management for Azure resources > Yes > Save. Then sign in again
#     (az account clear && az login --tenant <tenant-id>) so the token has the new role, apply,
#     and set the switch back to No.
#
# terraform destroy removes the assignments (revokes the console's access).

terraform {
  required_version = ">= 1.3"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.0"
    }
  }
}

provider "azurerm" {
  features {}
  # azurerm 4.x needs a subscription for its own API calls even when assigning at a management
  # group: the az CLI default subscription (az account set) or ARM_SUBSCRIPTION_ID.
}

variable "security_scanning" {
  type        = bool
  default     = false
  description = "Also assign Security Reader (read-only), for the console's security scanner."
}

variable "tenant_id" {
  type        = string
  description = "Tenant ID (also the ID of the Tenant Root Management Group)."
  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", var.tenant_id))
    error_message = "tenant_id must be a GUID: Microsoft Entra ID > Overview > Tenant ID."
  }
}

variable "principal_id" {
  type        = string
  description = "Object (principal) ID of the AtGlance service principal or managed identity (not the client ID)."
  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", var.principal_id))
    error_message = "principal_id must be the object (principal) ID GUID: Enterprise applications > atglance-cloud-connect > Object ID, or the VM > Identity > Object (principal) ID."
  }
}

variable "scope" {
  type        = string
  default     = "root"
  description = "root (Tenant Root Management Group), management_group, or subscriptions."
  validation {
    condition     = contains(["root", "management_group", "subscriptions"], var.scope)
    error_message = "scope must be root, management_group or subscriptions."
  }
}

variable "management_group_id" {
  type        = string
  default     = ""
  description = "With scope = management_group: the group's ID (its name, not its display name)."
}

variable "subscription_ids" {
  type        = list(string)
  default     = []
  description = "With scope = subscriptions: these subscriptions. Empty: every enabled subscription the signed-in account can see."
}

# Only read when scope = subscriptions and no IDs are given.
data "azurerm_subscriptions" "visible" {
  count = var.scope == "subscriptions" && length(var.subscription_ids) == 0 ? 1 : 0
}

locals {
  subscriptions = var.scope != "subscriptions" ? [] : (
    length(var.subscription_ids) > 0 ? var.subscription_ids : [
      for s in data.azurerm_subscriptions.visible[0].subscriptions : s.subscription_id
      if s.state == "Enabled" && lower(s.tenant_id) == lower(var.tenant_id)
    ]
  )

  scopes = (
    var.scope == "root" ? ["/providers/Microsoft.Management/managementGroups/${var.tenant_id}"] :
    var.scope == "management_group" ? ["/providers/Microsoft.Management/managementGroups/${var.management_group_id}"] :
    [for id in local.subscriptions : "/subscriptions/${lower(id)}"]
  )

  roles = concat(["Reader", "Cost Management Reader"], var.security_scanning ? ["Security Reader"] : [])

  assignments = {
    for pair in setproduct(local.scopes, local.roles) : "${pair[0]}|${pair[1]}" => {
      scope = pair[0]
      role  = pair[1]
    }
  }
}

resource "azurerm_role_assignment" "atglance" {
  for_each = local.assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = var.principal_id
  principal_type       = "ServicePrincipal" # also right for managed identities
  description          = "AtGlance Azure Cloud Connect (read-only)"
  # A new service principal may not have replicated yet.
  skip_service_principal_aad_check = true

  lifecycle {
    precondition {
      condition     = var.scope != "management_group" || var.management_group_id != ""
      error_message = "scope = management_group needs -var management_group_id=<group-id>."
    }
  }
}

check "has_scopes" {
  assert {
    condition     = length(local.scopes) > 0
    error_message = "No subscription to assign: the signed-in account sees no enabled subscription in this tenant. Pass -var 'subscription_ids=[...]' or sign in to the right tenant (az login --tenant <tenant-id>)."
  }
}

output "scopes" {
  description = "Where the roles were assigned."
  value       = local.scopes
}

output "role_assignment_ids" {
  value = [for a in azurerm_role_assignment.atglance : a.id]
}
