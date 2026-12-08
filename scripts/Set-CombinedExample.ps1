#requires -Version 7.0
$ErrorActionPreference = 'Stop'

function Get-AzdValue([string]$Name) {
    $value = azd env get-value $Name
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($value)) {
        throw "Missing azd output '$Name'. Select and provision the intended environment first."
    }
    return ($value | Out-String).Trim()
}

$subscriptionId = Get-AzdValue 'AZURE_SUBSCRIPTION_ID'
$resourceGroup = Get-AzdValue 'AZURE_RESOURCE_GROUP'
$functionName = Get-AzdValue 'AZURE_FUNCTION_NAME'
$accountName = Get-AzdValue 'FOUNDRY_ACCOUNT_NAME'
$projectName = Get-AzdValue 'FOUNDRY_PROJECT_NAME'
$projectEndpoint = (Get-AzdValue 'FOUNDRY_PROJECT_ENDPOINT').TrimEnd('/')
$apiUrl = (Get-AzdValue 'TICKET_API_URL').TrimEnd('/')

if ($projectEndpoint -ne "https://$accountName.services.ai.azure.com/api/projects/$projectName") {
    throw 'The Foundry endpoint does not match the selected account and project.'
}
if ($apiUrl -ne "https://$functionName.azurewebsites.net/api") {
    throw 'The ticket API URL does not match the selected Function App.'
}

$keyName = 'foundry-ticket-demo'
$keyJson = az functionapp function keys list --subscription $subscriptionId `
    --resource-group $resourceGroup --name $functionName `
    --function-name LookupTicket --output json
if ($LASTEXITCODE -ne 0) { throw 'Unable to read function-specific keys.' }
$functionKey = ($keyJson | ConvertFrom-Json).$keyName
if ([string]::IsNullOrWhiteSpace($functionKey)) {
    az functionapp function keys set --subscription $subscriptionId `
        --resource-group $resourceGroup --name $functionName `
        --function-name LookupTicket --key-name $keyName --output none
    if ($LASTEXITCODE -ne 0) { throw 'Unable to create the dedicated Foundry function key.' }
    $keyJson = az functionapp function keys list --subscription $subscriptionId `
        --resource-group $resourceGroup --name $functionName `
        --function-name LookupTicket --output json
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read the dedicated Foundry function key.' }
    $functionKey = ($keyJson | ConvertFrom-Json).$keyName
}
if ([string]::IsNullOrWhiteSpace($functionKey)) {
    throw 'Azure returned no value for the dedicated Foundry function key.'
}

$armToken = az account get-access-token --subscription $subscriptionId `
    --resource https://management.azure.com --query accessToken --output tsv
if ($LASTEXITCODE -ne 0) { throw 'Unable to authenticate to Azure Resource Manager.' }
$connectionId = "/subscriptions/$subscriptionId/resourceGroups/$resourceGroup/providers/Microsoft.CognitiveServices/accounts/$accountName/projects/$projectName/connections/ticket-api"
$connectionBody = @{
    properties = @{
        category = 'CustomKeys'
        authType = 'CustomKeys'
        target = $apiUrl
        credentials = @{
            keys = @{ 'x-functions-key' = $functionKey }
        }
        metadata = @{ ApiType = 'Azure' }
    }
} | ConvertTo-Json -Depth 10

# Send secrets only in memory to Azure; never place them in files or CLI arguments.
$null = Invoke-RestMethod -Method Put `
    -Uri "https://management.azure.com${connectionId}?api-version=2025-06-01" `
    -Headers @{ Authorization = "Bearer $armToken" } `
    -ContentType 'application/json' -Body $connectionBody
$connectionBody = $null
$functionKey = $null
$keyJson = $null
$armToken = $null

$token = az account get-access-token --subscription $subscriptionId `
    --resource https://ai.azure.com --query accessToken --output tsv
if ($LASTEXITCODE -ne 0) { throw 'Unable to authenticate to Foundry.' }
$headers = @{ Authorization = "Bearer $token" }
$root = Split-Path $PSScriptRoot -Parent
$agent = Get-Content -Raw (Join-Path $root 'foundry\ticket-agent.json') | ConvertFrom-Json
$spec = Get-Content -Raw (Join-Path $root 'openapi\ticket-api-foundry.json') | ConvertFrom-Json
$spec.servers[0].url = $apiUrl
$tool = @{
    type = 'openapi'
    openapi = @{
        name = 'ticket_status'
        description = 'Read the current status of a caller-provided synthetic ticket.'
        spec = $spec
        auth = @{
            type = 'project_connection'
            security_scheme = @{ project_connection_id = $connectionId }
        }
    }
}
$agent.definition | Add-Member -NotePropertyName tools -NotePropertyValue @($tool)
$agents = Invoke-RestMethod -Uri "$projectEndpoint/agents?api-version=v1" -Headers $headers
if ($agents.has_more) {
    throw 'Agent listing is paginated. Check for the named ticket agent before running this small-demo setup.'
}
$existing = $agents.data | Where-Object { $_.name -eq $agent.name }
if ($existing) {
    $uri = "$projectEndpoint/agents/$($agent.name)/versions?api-version=v1"
    $body = @{ definition = $agent.definition } | ConvertTo-Json -Depth 50
} else {
    $uri = "$projectEndpoint/agents?api-version=v1"
    $body = $agent | ConvertTo-Json -Depth 50
}
$created = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers `
    -ContentType 'application/json' -Body $body
$endpointBody = Get-Content -Raw (Join-Path $root 'foundry\endpoint.json')
$null = Invoke-RestMethod -Method Patch `
    -Uri "$projectEndpoint/agents/$($agent.name)?api-version=v1" -Headers $headers `
    -ContentType 'application/merge-patch+json' -Body $endpointBody
$token = $null
$headers = $null
$version = if ($existing) { $created.version } else { $created.versions.latest.version }
Write-Output "Configured Foundry agent '$($agent.name)', version $version."
Write-Output "Project: $projectEndpoint"
Write-Output "Ticket API: $apiUrl"
