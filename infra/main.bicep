targetScope = 'subscription'

@minLength(1)
@maxLength(64)
param environmentName string

@minLength(1)
param location string

var tags = {
  'azd-env-name': environmentName
}

resource resourceGroup 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: 'rg-voice-ticket-${environmentName}'
  location: location
  tags: tags
}

module resources 'resources.bicep' = {
  name: 'ticket-api'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
  }
}

output AZURE_LOCATION string = location
output AZURE_RESOURCE_GROUP string = resourceGroup.name
output AZURE_FUNCTION_NAME string = resources.outputs.functionName
output TICKET_API_URL string = resources.outputs.apiUrl
