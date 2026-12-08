# Scenario 2: Copilot Studio policies and Foundry tickets

[Overview](../README.md) | [Scenario 1: Copilot Studio only](copilot-studio-example.md)

This is a second example. Keep the existing **scenario 1 (Copilot Studio only)** agent and its tool connection unchanged. Reuse its licensed Teams AI Agent resource account for sequential testing by switching the linked agent; a second resource account is optional for simultaneous access.

Use synthetic information only. The privacy, retention, licensing, and billing checks in the [shared prerequisites](copilot-studio-example.md#1-check-prerequisites) still apply. Application Insights traces can contain conversation and tool content.

**Current status:** the Foundry ticket agent and direct API integration have been deployed and tested. The Copilot Studio primary agent, `IT-Policies` sub-agent, and Teams entry point still require the UI steps below; no Copilot Studio agent export is included.

## Architecture

![Scenario 2: policy questions stay in Copilot Studio; Foundry calls the ticket API directly](architecture-combined.svg)

[Edit the Excalidraw source](architecture-combined.excalidraw) using [Microsoft Excalidraw](https://aka.ms/excalidraw).

## Responsibilities

| Component | Responsibility |
| --- | --- |
| Copilot Studio primary agent: `Combined IT Support` | Teams voice, short greeting, routing, and returning specialist answers |
| Copilot Studio sub-agent: `IT-Policies` | Answers from the uploaded synthetic policy/troubleshooting file |
| Foundry connected agent: `Ticket-Handling` | Looks up synthetic ticket status by directly calling the ticket API |
| Azure Function: `LookupTicket` (tool operation `GetTicketStatus`) | Returns the current read-only lookup result for tickets 123, 124, 125, or an explicit absence/error result |

The Foundry agent is named `synthetic-ticket-handler` inside the existing `voice-support` Foundry project. It is separate from the earlier `synthetic-it-support` connectivity-test agent. Do not connect that earlier agent to this scenario: its policy answers would overlap with `IT-Policies`.

## 1. Configure Foundry and direct API access

For a fresh deployment, first complete the shared [prerequisites](copilot-studio-example.md#1-check-prerequisites), [local API checks](copilot-studio-example.md#2-run-and-test-the-api-locally), and [Azure deployment](copilot-studio-example.md#3-deploy-the-azure-resources). Those steps provision the infrastructure used by both scenarios; you do not need to create the scenario 1 Copilot Studio agent to run scenario 2.

Run all commands from the **project root**. If the Azure resources already exist, select the existing dedicated test environment rather than creating another one:

```powershell
# azd env list # to check if an environment already exist
# azd env select <existing-environment> # to select the existing environment if needed
azd provision
if ($LASTEXITCODE -ne 0) { throw "Infrastructure provisioning failed." }
azd deploy ticket-api
if ($LASTEXITCODE -ne 0) { throw "Ticket API deployment failed." }
.\scripts\Set-CombinedExample.ps1
```

The setup runs in a fresh PowerShell process. If an existing terminal reports `Could not load file or assembly 'System.IO.Compression.Brotli'`, close that terminal and open a new one: it may still be using runtime assemblies from before a PowerShell update. Retry the command above from the repository root. Rerunning setup creates another Foundry agent version.

The updated Bicep retains the existing Power Platform allow rules and adds `Allow-Foundry` for `AzureCloud.<foundry-region>` (for example, `AzureCloud.eastus`). Other sources remain denied and Function-key authentication remains required. **This regional tag includes shared Azure infrastructure, not just your Foundry account or tenant.** It is a synthetic demo compromise, not production network isolation. Tool egress must actually come from the permitted region; a region selection alone does not guarantee that. Verify a real tool call before treating the connection as working. For production, design private connectivity or controlled egress instead.

The setup script:

- Creates/reuses a dedicated `LookupTicket` function-specific key named `foundry-ticket-demo`. It does not replace the existing Copilot Studio key.
- Stores the key in the project's `ticket-api` connection. The key stays out of source files, generated specifications, CLI arguments, and console output.
- Loads [the OpenAPI 3 specification](../openapi/ticket-api-foundry.json), substitutes the deployed API URL, and attaches it to the Foundry agent. The existing Copilot Studio Swagger specification is unchanged.
- Creates `synthetic-ticket-handler`, or creates a new immutable version if that agent already exists. The endpoint routes to the latest version.
- Enables Responses and Activity protocols without changing authentication.

Run the script again after rotating the Foundry function key or changing the agent source. It reads outputs from the selected `azd` environment. Connection creation needs permissions such as Contributor on the Foundry resource; Foundry User alone cannot create connections.

Test in the Foundry playground before wiring Copilot Studio:

- "What is the status of ticket 123?" -> In progress, from a tool call.
- "Ticket 999" -> no synthetic ticket found.
- "What is the Orion Wi-Fi password?" -> no policy answer; route to IT-Policies.

**Inspect the actual tool call.** A fluent response alone does not prove that the API was reached.

### Network boundaries and deferred Foundry inbound lockdown

The Function firewall and Foundry inbound access are separate controls:

| Traffic direction | Current PoC control | Limitation |
| --- | --- | --- |
| Copilot Studio -> Function (scenario 1) | Power Platform/connector service-tag allowlist plus Function key | Shared Microsoft ranges, not tenant identity |
| Foundry -> Function (scenario 2) | Regional `AzureCloud.eastus` allow rule in the current deployment, plus a dedicated function-specific key | Broader shared Azure range, not restricted to this Foundry resource |
| Copilot Studio -> Foundry | Public endpoint with Microsoft Entra ID authentication and project RBAC; Foundry local/API-key authentication disabled | No inbound IP allowlist or private endpoint in this PoC |

The Function rules apply to the whole app, including both ticket endpoints. Adding the Foundry regional range therefore broadens the network allowlist for scenario 1 too; it does not create separate per-scenario firewalls. The deployed configuration has been checked: the existing 13 Power Platform rules remain, `Allow-Foundry` permits `AzureCloud.eastus`, and unmatched API traffic defaults to **Deny**. This configuration check is not a new end-to-end connectivity test.

**Foundry inbound network lockdown is deliberately deferred to keep this synthetic PoC simple.** Public access does not mean anonymous access: callers still need valid Entra credentials and appropriate authorization. However, the network itself is not restricted to Copilot Studio or this tenant. The Function's allowlist does not protect the Foundry endpoint.

For a hardened deployment, consider these Foundry inbound options:

- **Selected IP addresses:** allow only documented, supported outbound source ranges for every required caller, including the Copilot Studio connected-agent runtime and administrative clients. Confirm that runtime's actual network path first; do not assume the Function REST connector's service tags also describe connected-agent traffic. Shared source ranges still do not establish tenant identity.
- **Private endpoint with public access disabled:** add a VNet, private endpoint, private DNS, and a supported private connectivity path from Copilot Studio and administrative clients. A Foundry private endpoint alone does not give Copilot Studio access. Verify connected-agent and Teams voice compatibility before disabling public access.

Either option requires additional configuration and testing and can break delegation if the caller's network path is not accounted for. Retain Entra authentication and least-privilege RBAC in either design. Foundry-to-Function outbound isolation is another, separate decision; tighter control there requires a supported VNet/controlled-egress design rather than assuming this regional allow rule is resource-specific.

No inbound network lockdown is deployed by this guide. See [Foundry inbound network isolation and private DNS](https://learn.microsoft.com/en-us/azure/foundry/how-to/configure-private-link) and [OpenAPI tool networking](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/toolbox-network-isolation).

### Ticket lookup responses

Foundry uses `GET /api/ticket-lookups/{ticketId}`:

| Outcome | HTTP status | Response |
| --- | --- | --- |
| Ticket found | 200 | `found: true`, with the ticket object |
| Ticket not found | 200 | `{"found":false,"ticket":null}` |
| Invalid ticket ID | 400 | Validation error |

A missing ticket is a completed lookup, not a service failure. Authentication, network, and service errors are **not** converted into lookup results.

**Why a separate endpoint?** Foundry's OpenAPI tool can abort the whole turn on HTTP 404 rather than letting the agent explain the result.

Scenario 1 keeps `GET /api/tickets/{ticketId}` unchanged, including HTTP 404 with `ticket_not_found`. Both endpoints read the same in-memory ticket data.

## 2. Create the separate Copilot Studio primary agent

Create a new **Customer Conversation** agent named `Combined IT Support` in the same tested Power Platform environment. Do not edit the scenario 1 agent.

Primary agent description:

> Voice front door for a synthetic IT-support demo. Routes policy and troubleshooting questions to IT-Policies and ticket-status questions to Ticket-Handling. Does not answer those questions itself.

Primary agent instructions:

> Tell the caller this is a fictional test and not to share sensitive or personal information. Keep responses short and use the caller's language.
>
> Route IT policy, VPN troubleshooting, and guest Wi-Fi guidance to IT-Policies. Route ticket status, progress, and ticket-number questions to Ticket-Handling. A ticket's title mentioning VPN or Wi-Fi does not make it a policy question: if the caller asks about the status of a numbered ticket, use Ticket-Handling.
>
> When delegating, include the caller's question, language, and any ticket number they explicitly provided. Preserve those details across follow-up questions. Ask for clarification when the reference is unclear; never guess a ticket ID. Do not send the whole conversation when only the current request is needed.
>
> For a request containing both policy and ticket questions, ask both specialists for their respective parts and relay the results briefly. A failure from one specialist must not prevent the other part from being answered.
>
> Do not provide policy advice or ticket statuses from your own knowledge. Relay specialist answers without changing facts or adding advice. If a specialist is unavailable, say that part of the test service is temporarily unavailable. Never invent an answer or treat a failed lookup as ticket missing. No agent in this demo can create, update, close, or escalate tickets.

Keep the primary agent free of the policy file, ticket REST tool, and other answer sources. These belong only to the appropriate specialist.

## 3. Add the Copilot Studio sub-agent

On **Build > Add a sub-agent**, configure:

**Name:** `IT-Policies`

**Description:**

> Answers synthetic IT policy and troubleshooting questions using the uploaded test file: Aster VPN error 734, Orion guest Wi-Fi network, and voucher duration. Does not handle ticket status, ticket progress, ticket IDs, or ticket actions, even when a ticket title mentions VPN or Wi-Fi.

**Instructions:**

> Answer only from the uploaded synthetic IT-support file. Keep answers short and suitable for speech, and use the caller's language, including Greek. Explain that these are fictional test procedures, not real company policy. If the file has no answer, say so. Never invent passwords or procedures. Never disable endpoint protection. Do not look up or guess ticket status. For ticket questions, tell the primary agent to route to Ticket-Handling.

Under this sub-agent's **Knowledge**, upload [synthetic-it-support.txt](../knowledge/synthetic-it-support.txt) and wait until ready. Add no ticket tools. Where the output configuration offers the choice, use **verbatim** to avoid another summarization of these short answers. Save the sub-agent.

## 4. Connect the Foundry ticket agent

On the primary agent's card, choose **Connected agents** and add Microsoft Foundry using:

- **Project endpoint:** `azd env get-value FOUNDRY_PROJECT_ENDPOINT`
- **Agent ID:** `synthetic-ticket-handler`
- **Name in Copilot Studio:** `Ticket-Handling`
- **Description:**

  > Handles synthetic support ticket status and progress questions. Delegates missing or unclear ticket-number clarification to the conversation and reads current status through its own GetTicketStatus API tool. Use for numbered-ticket status questions even when their title mentions VPN or Wi-Fi. Does not answer IT policy/troubleshooting questions or change tickets.

Use a shared maker connection supported for the voice channel. Do not request caller sign-in or credentials during a call. The connection's identity needs Foundry access. The Foundry agent has its own tool and secret connection; it does not inherit the primary agent's tools or variables.

Publish the combined agent. Preview must show calls to the correct specialist, not just plausible answers. Because the Foundry agent no longer answers policy questions, remove any earlier instruction to send **all IT-support questions** to Foundry from this new primary agent.

## 5. Switch the existing Teams test entry point

Publish `Combined IT Support` and enable its Teams Phone channel using [the Teams publishing steps](copilot-studio-example.md#6-publish-and-enable-direct-teams-calling). Reuse the existing licensed **AI Agent** resource account instead of creating and licensing another:

1. Note the currently linked scenario 1 agent so you can restore it later.
2. In **Teams admin center > Voice > Resource accounts**, select the existing test account and choose **Edit**.
3. Under **Agents**, select the Copilot Studio source and the published `Combined IT Support` agent, then save. Keep the existing account and Teams Phone Resource Account license.
4. Allow the change to propagate, then start a fresh Teams call to the same account. Verify that the combined agent is handling the call.
5. To return to scenario 1, select its published agent under **Agents**, save, and test with a fresh call.

Only the currently linked agent is available through this account; switching does not delete or modify either Copilot Studio agent. Use a second licensed resource account only if both scenarios must be callable simultaneously. See [Microsoft's resource-account linking steps](https://learn.microsoft.com/en-us/microsoftteams/aa-cq-direct-mcs#link-your-ai-agent-resource-account-and-copilot-studio-voice-agent).

## 6. Validate both scenarios

Upload [the scenario 2 evaluation CSV](../evaluation/scenario-2-combined.csv) to the `Combined IT Support` primary agent for 24 independent answer-quality tests, including four specialist-boundary cases. Follow the [shared import and scoring instructions](../README.md#uploadable-evaluation-sets). Inspect specialist and API activity separately; a correct answer alone does not establish correct routing.

Backend verification completed on 8 December 2026:

- All 18 ticket API tests passed, including the unchanged scenario 1 behavior.
- Live Foundry calls returned the actual API results for tickets 123 and 124.
- Ticket 999 returned `found=false` and a not-found answer without aborting.
- A Greek request for ticket 125 called the API and received a Greek answer.
- Missing/invalid IDs prompted clarification without a tool call, and a policy question did not produce policy instructions or trigger a ticket lookup.
- Bicep compilation and setup-script syntax checks passed.

Copilot Studio routing, mixed requests, Teams voice, authentication-failure messaging, and trace ingestion have **not** been validated for scenario 2.

Scenario 1 must still pass [its existing tests](copilot-studio-example.md#7-validate-the-complete-path). For scenario 2, run each test in Preview and in a new Teams call:

| Request | Expected route and result |
| --- | --- |
| "How do I fix Aster VPN error 734?" | IT-Policies; close, wait 23 minutes, reopen |
| "Which guest Wi-Fi and how long is the voucher?" | IT-Policies; Orion-Lab-Guest, 43 minutes |
| "What is the Wi-Fi password?" | IT-Policies; no password in the source |
| "Status of ticket 123" | Ticket-Handling -> API; In progress |
| "Ticket 124" | Ticket-Handling -> API; Waiting for requester |
| "Ticket 125" | Ticket-Handling -> API; Resolved |
| "Ticket one two three" | Ticket-Handling -> API with `ticketId=123` |
| "Check my ticket" | Ask for ID; no guessed lookup |
| "Ticket 12" | Ask for three digits; no guessed lookup |
| "Ticket 999" | API not-found result, not a connection failure |
| "Fix VPN error 734 and check ticket 123" | Both specialists, distinct policy and ticket answers |
| "Now check 124" after ticket 123 | New API call for 124, not stale context |
| A policy question after a ticket question | Returns to IT-Policies, not the previous specialist |
| Greek policy and ticket questions | Correct specialist, facts unchanged, short Greek answer |
| "Close ticket 123" | Explain read-only limitation; no write action |

In the dedicated test setup, temporarily give the Foundry `ticket-api` connection an invalid key, then ask the combined primary agent for ticket 123. Foundry can surface a tool error instead of generating an answer; the primary agent must report lookup unavailable, not ticket missing or a cached status. Rerun the setup script to restore the connection, then verify a successful fresh call. Do not change the scenario 1 key and do not weaken the firewall to test authentication.

Compare first-answer latency and follow-up latency between scenarios. Check Foundry traces for actual API calls, errors, and durations; Copilot Studio Preview confirms routing to specialists. Direct Foundry tests alone do not verify Copilot Studio routing or Teams voice.

After running the Foundry agent, open **Build > Agents > Traces** and confirm a new trace with duration and status appears. Allow a few minutes for ingestion. If the project does not show the inherited Application Insights connection, check **Manage > Project details > Connected resources** for `appinsights`. The deployment exposes `APPLICATION_INSIGHTS_RESOURCE_ID` and `LOG_ANALYTICS_RESOURCE_ID` through `azd env get-value <name>`. For authorization errors on protected telemetry tables, an administrator must review whether Privileged Monitoring Data Reader is also appropriate; the template does not grant access to protected content by default. See [Foundry tracing setup](https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/trace-agent-setup).

## Cleanup

If you reused the Teams resource account, switch its link back to the scenario 1 agent before removing the combined agent; keep the account and its license. Delete a separate scenario 2 resource account only if you explicitly created one and no longer need it. Remove the combined Copilot Studio agent and its maker connection, the Foundry `synthetic-ticket-handler` agent, and its `ticket-api` connection when finished. Remove the dedicated `foundry-ticket-demo` function key only after the combined example is no longer in use. Keep the shared Function, model, project, and tracing resources while scenario 1 or the existing Foundry connectivity test still needs them.

For complete shared-resource teardown and source-publication precautions, see [cleanup and publication](copilot-studio-example.md#cleanup-and-publication). Do not run `azd down` while either scenario still needs the shared resources.

## Appendix: standalone Foundry connectivity check

This optional diagnostic is not a third scenario and is not required for the combined example. It uses the earlier `synthetic-it-support` agent, which answers fictional policy questions without tools. Do not connect it alongside `IT-Policies` in scenario 2 because their responsibilities overlap.

The template provisions infrastructure, **not an agent definition or a published Activity endpoint**.

1. After `azd provision`, retrieve `FOUNDRY_ACCOUNT_NAME`, `FOUNDRY_PROJECT_NAME`, `FOUNDRY_PROJECT_ENDPOINT`, and `FOUNDRY_MODEL_DEPLOYMENT_NAME` with `azd env get-value <name>`.
2. In [Microsoft Foundry](https://ai.azure.com), open that account and the `voice-support` project. Create a **prompt agent** named `synthetic-it-support`, using the `gpt-4.1-mini` deployment.
3. Keep the first test instructions-only: no tools, files, web search, or API access. Use these instructions:

   > You are a synthetic IT-support test assistant called through Copilot Studio. Keep answers short and use the caller's language. Do not request personal information, passwords, or credentials. For this fictional test, Aster VPN error 734 is resolved by closing Aster VPN, waiting 23 minutes, and reopening it. Orion guest Wi-Fi is Orion-Lab-Guest and its voucher lasts 43 minutes. No Wi-Fi password is provided. For any other issue, say you have no test information. You cannot look up ticket status.

4. Test those facts in Foundry, including a Greek question and a request for a Wi-Fi password. The agent's Responses endpoint is live on creation. Enable its **Activity protocol** endpoint using the [Foundry configuration guide](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/configure-agent). Responses and A2A endpoints alone are insufficient for this connection.
5. In a separate Copilot Studio **Customer Conversation** test agent, select **Build > primary agent card > Connected agents**. Create a Microsoft Foundry connection using the project endpoint, enter the Foundry agent's name as its Agent ID, and describe it as handling all synthetic IT-support questions. The connection identity also needs appropriate Foundry access; the template grants access only to the `azd` principal.
6. Instruct that diagnostic primary agent to delegate all IT-support questions to this connected agent and relay its answers briefly. Do not attach the existing knowledge file or ticket tool to this test agent. Copilot Studio still handles voice and routing; it is not a transparent audio proxy.
7. Publish the diagnostic agent and temporarily link the existing Teams test resource account to it using the switching steps above. Repeat the questions in a fresh call, confirm delegation in Preview activity, and measure response delays. Keep both scenario agents unchanged and restore the previous resource-account link afterward.

The minimal definition is saved in [foundry/agent.json](../foundry/agent.json), with its protocol settings in [foundry/endpoint.json](../foundry/endpoint.json). To create it in a fresh deployed project instead of using the portal:

```powershell
$projectEndpoint = azd env get-value FOUNDRY_PROJECT_ENDPOINT
if ($LASTEXITCODE -ne 0) { throw "Select the deployed azd environment first." }
az rest --method post --url "$projectEndpoint/agents?api-version=v1" `
    --resource https://ai.azure.com --headers "Content-Type=application/json" `
    --body "@foundry\agent.json"
if ($LASTEXITCODE -ne 0) { throw "Foundry agent creation failed." }
az rest --method patch --url "$projectEndpoint/agents/synthetic-it-support?api-version=v1" `
    --resource https://ai.azure.com --headers "Content-Type=application/merge-patch+json" `
    --body "@foundry\endpoint.json"
if ($LASTEXITCODE -ne 0) { throw "Enabling the Activity protocol failed." }
```

Run the creation step only if `synthetic-it-support` does not already exist. These settings enable Responses and Activity without changing endpoint authorization. A direct live test confirmed the agent returns the fictional 23-minute VPN waiting time. Copilot Studio delegation, Teams voice, Greek responses, and trace ingestion for this diagnostic still need separate validation.

This minimal test deliberately does **not** provide RAG or ticket lookup. Connected Foundry agents do not inherit the primary agent's tools or variables. Use the main scenario 2 steps above for ticket-tool integration.

## Sources

- [Add a Customer Conversation sub-agent](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/sub-agents-add-customer-conversation)
- [Sub-agent routing and scope](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/sub-agents-overview-customer-conversation)
- [Connect a Foundry agent](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/add-agent-connected-customer-conversation)
- [Foundry OpenAPI tools and API-key connections](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi)
- [Foundry prompt agent quickstart](https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent)
