// AtGlance Azure Cloud Connect: the same read-only role assignments on one subscription,
// for tenants where the Tenant Root Management Group cannot be used. Deploy once per
// subscription; subscriptions created later need their own deployment.
//
//   az deployment sub create --subscription <subscription-id> --location <region> \
//     --template-file role-assignments-subscription.bicep --parameters principalId=<object-id>
targetScope = 'subscription'

@description('Object (principal) ID of the AtGlance service principal or managed identity.')
param principalId string

@description('ServicePrincipal for both an app registration and a managed identity.')
param principalType string = 'ServicePrincipal'

var roles = {
  reader: 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
  costManagementReader: '72fafb9e-0641-4937-9268-a91bfd8191a3'
}

resource assignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for role in items(roles): {
  name: guid(subscription().id, principalId, role.value)
  properties: {
    principalId: principalId
    principalType: principalType
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', role.value)
    description: 'AtGlance Azure Cloud Connect (read-only)'
  }
}]
