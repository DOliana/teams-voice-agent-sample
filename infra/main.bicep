targetScope = 'subscription'

@minLength(1)
@maxLength(64)
param environmentName string

@minLength(1)
param location string

@description('Object ID of the maker or deployment principal that will create and test the Foundry agent.')
@minLength(1)
param principalId string

@description('Region for Foundry and its model; must support Agent Service and gpt-4.1-mini.')
param foundryLocation string = location

@description('Additional tags applied to the resource group and taggable resources. Required azd tags take precedence.')
param additionalTags object = {}

var tags = union(additionalTags, {
  'azd-env-name': environmentName
})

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
    foundryLocation: foundryLocation
  }
}

module foundry 'foundry.bicep' = {
  name: 'foundry'
  scope: resourceGroup
  params: {
    location: foundryLocation
    tags: tags
    principalId: principalId
  }
}

output AZURE_LOCATION string = location
output AZURE_RESOURCE_GROUP string = resourceGroup.name
output AZURE_FUNCTION_NAME string = resources.outputs.functionName
output TICKET_API_URL string = resources.outputs.apiUrl
output FOUNDRY_ACCOUNT_NAME string = foundry.outputs.accountName
output FOUNDRY_PROJECT_NAME string = foundry.outputs.projectName
output FOUNDRY_PROJECT_ENDPOINT string = foundry.outputs.projectEndpoint
output FOUNDRY_MODEL_DEPLOYMENT_NAME string = foundry.outputs.modelDeploymentName
output APPLICATION_INSIGHTS_RESOURCE_ID string = foundry.outputs.appInsightsResourceId
output LOG_ANALYTICS_RESOURCE_ID string = foundry.outputs.logAnalyticsResourceId
