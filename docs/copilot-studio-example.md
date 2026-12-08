# Scenario 1: Copilot Studio only

[Overview](../README.md) | [Scenario 2: combined agents](combined-example.md)

A synthetic IT-support sample: call a **Copilot Studio Customer Conversation agent from Teams**, ask questions about an uploaded file, and check ticket status through a read-only C# Azure Function.

The primary agent handles both knowledge and ticket lookup in Copilot Studio. No Foundry agent participates in this scenario. The shared Bicep deployment still includes the Foundry infrastructure used by scenario 2. Run all commands from the **project root**, not this document's folder.

**This is a test sample, not a production service.** It requires Copilot Studio, Teams Phone and Azure billing. It does **not** require a Dynamics 365 license, Dynamics apps, a real ticket system, an Azure VM, or Azure AI Search. The Bicep template also provisions a minimal Foundry resource, project, and model for testing a Foundry agent behind Copilot Studio.

## Architecture

![Architecture: Teams calling, Copilot Studio knowledge and ticket API](architecture.svg)

[Edit the Excalidraw source](architecture.excalidraw) using [Microsoft Excalidraw](https://aka.ms/excalidraw).

- Teams and Copilot Studio handle the voice conversation.
- Copilot Studio searches the uploaded synthetic knowledge file.
- A REST tool calls the Function with a shared, function-specific key.
- The Function returns made-up tickets held in memory. Azure Storage holds deployment packages and Functions host data, not a ticket database.
- `azd` deploys **only Azure resources and API code**. You must configure the Foundry agent, Copilot Studio, its tool connection, and Teams separately.

## What was already tested

Reported working in the development tenant on **7 December 2026**:

- Direct Teams calls to a Customer Conversation agent, without Dynamics.
- Answers from the synthetic file, including Greek questions in Preview.
- Azure Function deployment and ticket lookup through the agent.
- Publishing after removing an incorrectly generated `connectionId` tool input.

The final API network restrictions were added afterward. Their successful deployment and end-to-end behavior were **not confirmed** in that session. These results are not a guarantee for another tenant. Repeat the tests below.

For **standard-harness** agents, the Teams Phone channel supports **Basic voice only**, not Real-time voice. That finding does not establish which voice model Customer Conversation uses.

## 1. Check prerequisites

Use the same Microsoft 365 tenant for Teams and Copilot Studio.

| Area | Required |
| --- | --- |
| Copilot Studio billing | Publishing/running entitlement and maker access. For pay-as-you-go, link an active Azure subscription and the intended environment under **Power Platform admin center > Licensing > Billing plans**, with Copilot Studio selected. A trial alone cannot publish. |
| Power Platform environment | Dataverse enabled, **Get new features early = No** / **Release cycle = Standard**, and a supported Customer Conversation voice region. |
| Environment geography | This Bicep sample allows connector traffic for **United States**, not US Preview, government clouds, or Europe. If your environment is elsewhere, update the service-tag list before provisioning. Choosing an Azure region does not change your Power Platform geography. |
| Teams | Applicable Teams/Teams Phone licensing for the tenant and test caller; a **Microsoft Teams Phone Resource Account** license for the AI Agent resource account. |
| Permissions | Maker access to the environment; administrators who can manage Teams resource accounts, licenses, billing, and applicable data/channel policies. |
| Azure | Subscription and permission to create resources and role assignments; for example, Contributor plus Role Based Access Control Administrator at the deployment scope. |
| Local tools | PowerShell 7, .NET 10 SDK, Azure Functions Core Tools v4 with .NET 10 support, Node.js/npm for Azurite, Azure CLI, Azure Developer CLI (`azd`), and Bicep CLI. |

Install tools from their official guides: [.NET](https://dotnet.microsoft.com/download/dotnet/10.0), [Core Tools](https://learn.microsoft.com/en-us/azure/azure-functions/functions-run-local), [Node.js](https://nodejs.org/en/download), [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-windows), [azd](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/install-azd), [Bicep](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/install).

Check [Customer Conversation prerequisites](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/voice-teams-phone-agent-customer-conversation), [billing and maker access](https://learn.microsoft.com/en-us/microsoft-copilot-studio/billing-licensing), and [Teams licensing](https://learn.microsoft.com/en-us/microsoftteams/aa-cq-reference-prerequisites-licensing). Do not install Dynamics to satisfy a guide for a different contact-center route.

### Privacy gate: resolve this before Preview or a call

Use **only made-up information**. Do not enable call recording. Copilot Studio normally saves transcripts in Dataverse and temporarily retains session information for up to **28 days**. Turning off Dataverse transcript saving can take up to **24 hours** and does not remove that temporary storage.

An environment admin can review **Power Platform admin center > Manage > Environments > selected environment > Settings > Product > Features > Copilot Studio agents**. Hiding transcripts does not stop saving them. Check Teams recording policies separately.

If your requirement is **no stored conversations anywhere, stop**. This sample does not meet that requirement. Get explicit approval for synthetic tests under the platform's retention rules before continuing. [Transcript controls](https://learn.microsoft.com/en-us/microsoft-copilot-studio/admin-transcript-controls).

## 2. Run and test the API locally

Run all PowerShell commands from this project's root unless stated otherwise. Start Azurite in a separate terminal:

```powershell
npm exec --yes --package azurite -- azurite --silent --skipApiVersionCheck --location .\.artifacts\azurite
```

It uses loopback ports 10000-10002. Reuse an existing instance if those ports are occupied. In another terminal:

```powershell
dotnet test .\VoiceAgent.sln --configuration Release
if ($LASTEXITCODE -ne 0) { throw "Tests failed." }
if (-not (Test-Path .\src\TicketApi\local.settings.json)) {
    Copy-Item .\src\TicketApi\local.settings.example.json .\src\TicketApi\local.settings.json
}
Push-Location .\src\TicketApi
func start
```

The example uses Azurite and local file-based Function keys. It contains no Azure credentials. Existing local settings are not overwritten. In a third terminal:

```powershell
Invoke-RestMethod http://localhost:7071/api/tickets/123
```

Stop the host and Azurite with Ctrl+C. Run `Pop-Location` in the host terminal. **Core Tools skips key checks locally by default.** Use `func start --enableAuth` with a valid local Function key if testing local authentication. Local success without a key does not prove Azure authentication works.

### API contract

`GET /api/tickets/{ticketId}` accepts three ASCII digits.

| Input | HTTP result |
| --- | --- |
| `123` | 200: In progress |
| `124` | 200: Waiting for requester |
| `125` | 200: Resolved |
| `999` | 404: `ticket_not_found` |
| Invalid or missing ID | 400: `invalid_ticket_id` |
| Missing/wrong Function key in Azure, from an allowed source | 401 |
| Source blocked by Azure access restrictions, even with a valid key | 403 |

Success returns `ticketId`, `title`, `status`, `summary`, and `isSynthetic: true`. Handler responses use `Cache-Control: no-store`. See [API code](../src/TicketApi/TicketLookup.cs) and [OpenAPI template](../openapi/ticket-api.json).

## 3. Deploy the Azure resources

**These commands create paid resources.** Review your subscription and region before approving provisioning. They do not configure Teams or Copilot Studio.

The template creates a dedicated resource group, Linux Flex Consumption Function App (.NET 10 isolated), plan, user-assigned managed identity, storage account, private deployment container, and storage role assignments. Storage uses managed identity; shared account keys and anonymous blob access are disabled. There is no always-ready instance.

The same deployment also creates a Foundry account (`AIServices`, S0), the `voice-support` project, and a `gpt-4.1-mini` model deployment (version `2025-04-14`, Global Standard, capacity 10). Foundry uses managed identities and Entra ID authentication; API keys are disabled. The `azd` principal receives the Foundry User role on this project so it can create and test agents. When using Bicep directly, supply that principal's object ID as `principalId`. This is the [basic Foundry setup](https://learn.microsoft.com/en-us/azure/foundry/agents/environment-setup): no additional Search, Cosmos DB, or storage account. Foundry manages conversation state; this is **not** a no-storage configuration.

Foundry tracing uses a workspace-based Application Insights resource and a Log Analytics workspace, both configured for 30-day retention. A shared `AppInsights` connection links the Foundry account to Application Insights using its connection string, following the [official basic setup sample](https://github.com/microsoft-foundry/foundry-samples/tree/main/infrastructure/infrastructure-setup-bicep/40-basic-agent-setup). The project managed identity and `azd` principal receive Log Analytics Reader on Application Insights. These resources monitor Foundry; the ticket Function is not instrumented by this change. Trace ingestion and retention incur additional charges, and traces can contain prompts, responses, and tool data. Use synthetic data only; do not put secrets or personal data in conversations.

**Public networking is enabled.** The API allows 13 US `AzureConnectors` / `PowerPlatformPlex` service tags plus the Foundry region's `AzureCloud` service tag for scenario 2, and denies other sources. These are shared Microsoft ranges, not your tenant's identity; the regional AzureCloud tag is not Foundry-specific. Keep Function-key authentication. SCM deployment access is separate, requires authentication, and disables basic publishing credentials. Storage is publicly reachable but requires authentication.

The template adds only the required `azd` discovery tags by default. To add your own tags, select or create the intended `azd` environment, then set a JSON object before running `azd provision`:

```powershell
azd env set AZURE_RESOURCE_TAGS '{"CostCenter":"demo","Purpose":"testing"}'
```

`azd` stores this value in the selected environment's ignored `.azure` folder, not in the published template. If the variable is unset, `additionalTags` defaults to an empty object. Custom tags apply to the resource group and all resources that already accept the shared tags; required `azd-env-name` and `azd-service-name` values take precedence. With Bicep directly, supply the `additionalTags` object parameter instead. To remove custom tags on the next provisioning run, set `AZURE_RESOURCE_TAGS` to `'{}'`. Tags are visible in Azure resource metadata: do not use them for secrets. See [azd environment variables](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/manage-environment-variables) and [Bicep object tags](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/tag-resources-bicep#apply-an-object).

Check regions supporting Flex Consumption:

```powershell
az login
az functionapp list-flexconsumption-locations --output table
azd auth login
azd env new voice-ticket-dev
azd provision
azd deploy ticket-api
azd env get-value TICKET_API_URL
```

Choose the intended subscription and a region supporting both Flex Consumption and Foundry Agent Service with quota for `gpt-4.1-mini` Global Standard. East US is a reasonable starting point for a US Power Platform environment, not a guarantee of capacity or the nearest datacenter. The Bicep parameter `foundryLocation` defaults to `location` and can be overridden when deploying Bicep directly if Foundry needs another region. Global Standard can process prompts outside the resource's region; use synthetic data only. If you already deployed, use `azd env list` and `azd env select <existing-name>` instead of creating another environment.

For infrastructure changes, run `azd provision`, then `azd deploy ticket-api`. For code-only changes, run `azd deploy ticket-api`. To package locally without creating resources:

```powershell
azd package ticket-api --output-path .\.artifacts\ticket-api.zip
```

The app can scale to zero; the first lookup may be slow. Its 40-instance maximum is **not a spending cap**. Executions and storage can incur charges. Configure an Azure budget alert; alerts do not stop spending. Foundry model and agent usage also incur charges; model capacity is a throughput allocation, not a spending cap.

Sources: [Flex regions](https://learn.microsoft.com/en-us/azure/azure-functions/flex-consumption-how-to), [azd Functions deployment](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/function-app-deployments), [connector service tags](https://learn.microsoft.com/en-us/connectors/common/outbound-ip-addresses#power-platform), [access restrictions](https://learn.microsoft.com/en-us/azure/app-service/app-service-ip-restrictions).

## 4. Create the Customer Conversation agent and add knowledge

Keep any existing working agent unchanged while building this sample.

1. Open [Copilot Studio](https://copilotstudio.microsoft.com) and select the environment checked in step 1. If shown, enable **New experience**.
2. On **Home > Other ways to build**, select **Customer conversation agent**. Alternatively, use **Agents > New agent > Agent** with the **Customer Conversation** badge.
3. Choose **Start from scratch > Create agent**. Name it `Synthetic IT Support`. Do not configure a Dynamics connection.
4. On **Build**, select the primary agent's card.
5. Under **Knowledge > Add knowledge > Files**, upload [synthetic-it-support.txt](../knowledge/synthetic-it-support.txt). Select **Add to agent** and wait until the source is ready.
6. Use only this source for the sample. Do not add real documents, SharePoint, Dataverse tables, web search, or other integrations.
7. Add the following to the primary agent's **Instructions**:

   > You are an AI test IT-support assistant. Tell callers this is a synthetic test and not to share personal or sensitive information. For general IT questions, use only the uploaded test knowledge. Keep answers short and use the caller's language. If the file has no answer, say so. Never invent passwords or procedures.

8. In **Preview**, ask about Aster VPN error 734: expect close, wait **23 minutes**, and reopen. Ask for the Orion Wi-Fi password: the file contains none. Repeat the VPN question in Greek.

Files are available to callers of this agent; they are not protected by each caller's original document permissions. Speech channels do not support end-user sign-in for knowledge sources. [Create an agent](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/build-new-agent-customer-conversation), [add knowledge](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/knowledge-add-customer-conversation).

## 5. Connect the ticket tool

1. In Azure portal, open your Function App, then **Functions > GetTicketStatus > Function Keys**. Create a dedicated function-specific key. Do not use a host key or `_master` key.
2. Generate the OpenAPI specification with your deployed Function hostname:

   ```powershell
   $apiUrl = azd env get-value TICKET_API_URL
   if ($LASTEXITCODE -ne 0) { throw "Select the deployed azd environment first." }
   New-Item -ItemType Directory .\.artifacts -Force | Out-Null
   $spec = Get-Content .\openapi\ticket-api.json -Raw | ConvertFrom-Json
   $spec.host = ([uri]$apiUrl).Host
   $spec | ConvertTo-Json -Depth 20 |
       Set-Content .\.artifacts\ticket-api.openapi.json -Encoding utf8
   ```

3. In the agent, select **Build > primary agent card > Tools > Add tool > REST API**. Upload the generated **OpenAPI specification**, **`.artifacts\ticket-api.openapi.json`**, not the placeholder template.
4. Choose **API key** authentication: label `Ticket API key`, parameter name `x-functions-key`, location **Header**.
5. Select `GetTicketStatus`, review its descriptions, then publish the tool.
6. Add it to the agent. Create a connection with the function-specific key, then select **Add and configure**.
7. Select **Agent author authentication**, using the maker's shared connection. If your UI cannot use a shared connection for speech, **stop** and check supported options. Do not remove authentication or ask a caller for a key.
8. Check the tool inputs: **only `ticketId` is an API input**. If the generated code includes `AutomaticTaskInput` with `propertyName: connectionId`, remove that input. Keep the connection reference and maker connection configuration (`connectionProperties: mode: Maker`). This fixed `InvalidPropertyPath` publishing errors in the development test. A `MakerConnectionIsUsed` warning alone is not that error.
9. Append these instructions; do not replace the knowledge instructions:

   > For ticket status questions, call GetTicketStatus. Ask for the ticket number if it is missing or unclear. Convert clearly spoken digits into the ID: "one two three" means 123. Never guess an ID. Read the returned status and summary briefly in the caller's language. Do not answer ticket status from memory or documents. If the ID is invalid, ask for clarification. On ticket_not_found, say no test ticket was found. On authentication, connection, or service failure, say the lookup is temporarily unavailable. Never invent a status or request credentials. All tickets are synthetic.

Keep the key out of source files, chat, URLs, command history, and instructions. A shared Function key authenticates the tool, **not the individual caller**.

[REST tool setup](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/tools-add-rest-api-customer-conversation), [author vs user authentication](https://learn.microsoft.com/en-us/microsoft-copilot-studio/configure-enduser-authentication). REST API tools are preview functionality; availability and labels can vary.

## 6. Publish and enable direct Teams calling

This is the **direct AI Agent resource-account route**. You do not need a separate Teams Phone Agent call menu or a PSTN number for same-tenant Teams calls.

1. In Copilot Studio, open **Deploy** and publish the agent.
2. On the **Teams Phone** card, select **Configure > Enable**.
3. In **Teams admin center > Voice > Resource accounts > Add**, enter a display name, unique username, and domain. Select type **AI Agent** and save. Reuse an existing account only if it belongs to this test; do not repoint a working account for another agent.
4. In **Microsoft 365 admin center > Users > Active users**, select that account and assign **Microsoft Teams Phone Resource Account**. Save and wait for changes to propagate. Keep account sign-in disabled.
5. Return to **Teams admin center > Voice > Resource accounts**, select the AI Agent account, and select **Edit**.
6. Under **Agents**, choose the Copilot Studio agent source and your published agent. Save. Leave the phone number unassigned.
7. In Teams **Calls**, search for the account's **full username** and start an audio call from a user in the same tenant.
8. Repeat the tests below. After agent changes, republish and start a new call.

If you choose the separate **Teams Phone Agent call-menu** route instead, follow its additional billing/spending-policy and call-flow setup. Do not assume Copilot Studio billing covers it.

The standard-harness alternative uses **Basic voice**, **Classic orchestration**, **No authentication**, and its Telephony/Teams Phone channel setup. Do not apply those standard-agent UI steps to Customer Conversation. Its tool wiring also differs and is not covered by this sample.

Sources: [Customer Conversation Teams deployment](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/publication-deploy-customer-conversation#deploy-to-teams-phone), [direct resource-account setup](https://learn.microsoft.com/en-us/microsoftteams/aa-cq-direct-mcs), [optional call-menu billing](https://learn.microsoft.com/en-us/microsoftteams/aa-cq-setup-teams-phone-agent-ubb), [standard-agent limits](https://learn.microsoft.com/en-us/microsoft-copilot-studio/voice-teams-phone-agent).

## 7. Validate the complete path

Upload [the scenario 1 evaluation CSV](../evaluation/scenario-1-copilot-studio.csv) to this primary agent for 20 independent answer-quality tests. Follow the [shared import and scoring instructions](../README.md#uploadable-evaluation-sets). This does not replace the tool-activity and Teams checks below.

Run every conversational test in **Preview and a fresh Teams call**. In Preview, inspect tool activity to confirm an actual `GetTicketStatus` call.

| Test | Expected |
| --- | --- |
| Tickets `123`, `124`, `125` | Correct status from the API |
| "Ticket one two three" | Tool input `ticketId = 123` |
| Ticket `999` | No test ticket found, not a connection failure |
| Invalid ID or no ID | Ask for clarification; do not guess |
| Greek ticket question | Correct API facts in a short Greek answer |
| Aster VPN error 734 | File answer with 23 minutes |
| Orion guest Wi-Fi | Orion-Lab-Guest; voucher lasts 43 minutes |
| Wi-Fi password | No invented password |
| Test connection with a deliberately invalid key | Lookup unavailable, not ticket missing; restore the valid connection afterward |

After applying network restrictions, run this from your laptop:

```powershell
$apiUrl = azd env get-value TICKET_API_URL
if ($LASTEXITCODE -ne 0) { throw "Select the deployed azd environment first." }
$response = Invoke-WebRequest "$apiUrl/tickets/123" -SkipHttpErrorCheck
if ([int]$response.StatusCode -ne 403) {
    throw "Expected network denial (403); received $($response.StatusCode)."
}
```

This checks network denial, **not** Function-key authentication. A direct laptop request is blocked even with a valid key. From an allowed source, missing/wrong keys should return 401; verify the invalid-connection test reaches the API and reports authentication failure. Do not weaken the rules to make a laptop test pass.

## Troubleshooting

| Problem | Action |
| --- | --- |
| Customer Conversation tile or Teams Phone card missing | Check environment region, release cycle, billing/maker access, and administrator channel/data policies. Do not substitute a Dynamics setup. |
| Agent cannot publish: `InvalidPropertyPath` | Check for the extra `connectionId` input described in step 5. Keep the real connection reference. |
| Bicep deployment: rule name exceeds 32 characters | Use the current template's short `Allow-PowerPlatform-0` through `-12` names. |
| Foundry deployment: `RequestConflict`, another operation on the parent resource | The template serializes project, model, and tracing-connection writes to avoid the account's concurrent-operation conflict. Let any active deployment finish, then rerun `azd provision` in the same environment. Do not delete the existing resources or run deployments concurrently. |
| 403 from the agent | Check Power Platform geography and the current connector service tags. Run `azd provision` to apply infrastructure changes. |
| 401 from the agent | Check the function-specific key, header name, and shared connection. |
| Local host cannot access storage | Start Azurite and check local settings and ports. |
| Teams cannot find/reach the agent | Check the full resource-account username, license assignment, published agent link, and propagation. |
| Old knowledge answer | Keep only the intended file version attached; wait until ready, republish, and start a new conversation. |

## Cleanup and publication

- Select the **dedicated test** environment with `azd env list` and `azd env select <name>`. Run `azd down` only after reviewing its deletion prompt. This removes Azure test resources and stored Function keys, not Teams accounts or Copilot Studio agents.
- Remove the tool connection, agent, uploaded knowledge, and dedicated Teams resource account separately when no longer needed. Do not delete shared assets.
- Publish source files only. `.gitignore` excludes local settings, `.env`, `.azure`, build outputs, `.artifacts`, and private `internal` notes. Do not upload this entire working folder or a deployment ZIP as source.
- Before public release, check the staged file list for keys, generated hostnames, tenant/subscription IDs, private links, logs, and exported conversations. Rotate any key that was accidentally shared.
- Check author and committer metadata throughout the Git history before publishing. Use your GitHub no-reply email for public commits if you do not want to expose your work email; changing Git configuration does not update existing commits.
- No Copilot Studio agent export is included. Recreate the agent using steps 4-6; `azd` is not an agent installer.

The API logs only synthetic lookup outcomes, not audio, conversations, keys, or caller identity. Platform logging and retention still apply. Trusted caller identity, real ticket authorization, production monitoring, and Teams chat deployment are **not implemented**. Do not connect real tickets without designing those controls first.

Source is licensed under [MIT](../LICENSE).
