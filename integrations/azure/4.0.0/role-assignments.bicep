// AtGlance Azure Cloud Connect: read-only role assignments at a management group
// (normally the Tenant Root Management Group, whose ID is the tenant ID), so that every
// subscription under it, including ones created later, is visible to the console.
//
//   az deployment mg create --management-group-id <tenant-id> --location <region> \
//     --template-file role-assignments.bicep --parameters principalId=<object-id>
//
// principalId is the object ID of the service principal (Enterprise applications >
// atglance-cloud-connect > Object ID) or of the console's managed identity.
// Only Reader and Cost Management Reader are assigned: no write access.
targetScope = 'managementGroup'

@description('Object (principal) ID of the AtGlance service principal or managed identity.')
param principalId string

@description('ServicePrincipal for both an app registration and a managed identity.')
param principalType string = 'ServicePrincipal'

var roles = {
  reader: 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
  costManagementReader: '72fafb9e-0641-4937-9268-a91bfd8191a3'
}

resource assignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for role in items(roles): {
  // Deterministic name: deploying again changes nothing.
  name: guid(managementGroup().id, principalId, role.value)
  properties: {
    principalId: principalId
    principalType: principalType
    roleDefinitionId: tenantResourceId('Microsoft.Authorization/roleDefinitions', role.value)
    description: 'AtGlance Azure Cloud Connect (read-only)'
  }
}]

output roleAssignmentIds array = [for (role, i) in items(roles): assignments[i].id]
