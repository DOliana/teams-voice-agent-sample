# Teams voice agents for synthetic IT support

Two examples of **Copilot Studio Customer Conversation** agents called from Teams. Both answer fictional IT-support questions and look up made-up tickets through a read-only .NET Azure Function.

**For synthetic tests only, not production.** Copilot Studio, Teams Phone, Azure usage, and telemetry can incur charges. Neither example requires Dynamics 365, a real ticket system, an Azure VM, or Azure AI Search.

## Choose a scenario

| Scenario | How it works | Dedicated guide |
| --- | --- | --- |
| **1. Copilot Studio only** | One primary agent searches its uploaded knowledge file and calls the ticket API directly. | [Setup, diagram, and tests](docs/copilot-studio-example.md) |
| **2. Copilot Studio + Foundry** | A separate primary agent routes policy questions to a Copilot Studio `IT-Policies` sub-agent and ticket questions to a Foundry `Ticket-Handling` connected agent. Foundry calls the API itself. | [Setup, diagram, and tests](docs/combined-example.md) |

Keep the agents and their tool connections separate. For sequential Teams testing, reuse one licensed AI Agent resource account and switch its linked Copilot Studio agent between scenarios. A second resource account is optional, only if both scenarios must be callable at the same time. Both scenarios can share the Azure resources and synthetic ticket data.

### Scenario 1: Copilot Studio only

```mermaid
flowchart LR
    Teams <--> Agent["Copilot Studio agent"]
    Agent <--> Knowledge["IT knowledge"]
    Agent <--> API["Ticket API"]
```

### Scenario 2: Copilot Studio + Foundry

```mermaid
flowchart LR
    Teams <--> Router["Copilot Studio router"]
    Router <--> Policies["IT-Policies subagent"]
    Router <--> Foundry["Foundry ticket agent"]
    Foundry <--> API["Ticket API"]
```

## Shared components

- **Teams and Copilot Studio** provide the voice entry point, conversation handling, and spoken answers.
- **Synthetic knowledge** contains fictional VPN and guest Wi-Fi guidance.
- **Azure Functions** returns tickets 123, 124, and 125 from memory. It cannot create, update, close, or escalate tickets.
- **Foundry** provides the project, model deployment, and connected ticket agent used by scenario 2.
- **Application Insights and Log Analytics** support Foundry tracing.
- **Azure Storage** holds deployment packages and Functions host data, not a ticket database.

The shared Bicep template provisions Azure infrastructure for both scenarios, including Foundry and tracing resources even when you test scenario 1 alone. `azd` provisions infrastructure and deploys the Function API; it does **not** create or publish Copilot Studio agents or configure Teams. Scenario 2 includes a separate script to create or update its Foundry ticket agent.

## Getting started

1. Choose one of the scenario guides above.
2. Complete the [shared prerequisites and privacy checks](docs/copilot-studio-example.md#1-check-prerequisites).
3. Follow that guide's deployment, agent configuration, publishing, and tests.

Scenario 1 is the existing Copilot Studio-only baseline. Scenario 2's Foundry ticket integration has been deployed and tested; its Copilot Studio routing and Teams voice setup still need end-to-end validation. Each guide records its tested scope and remaining checks.

## Uploadable evaluation sets

| Copilot Studio primary agent | CSV file | Cases |
| --- | --- | --- |
| Scenario 1: `Synthetic IT Support` | [Scenario 1 test set](evaluation/scenario-1-copilot-studio.csv) | 20 |
| Scenario 2: `Combined IT Support` | [Scenario 2 test set](evaluation/scenario-2-combined.csv) | 24 |

Both files use `Question,Expected response` columns. The first 20 cases are identical for comparison: fictional policies, all three tickets, unknown tickets, missing/invalid IDs, read-only limits, Greek answers, and mixed requests. Scenario 2 adds four specialist-boundary cases. Expected responses describe answer meaning, not mandatory wording.

1. Open the appropriate **primary agent** in Copilot Studio, then **Evaluate > Create a test set** (or **New evaluation**).
2. Select **Single response > Upload a CSV file** and upload that scenario's CSV, not its knowledge file. Check the imported questions, expected responses, and Greek characters before running.
3. Choose **Compare meaning**, optionally also **General quality**, and use the same scoring settings and agent version choice for both scenarios. Avoid **Exact match** for naturally worded spoken answers.
4. Under **User profile > Manage**, select an account with the required connections and access. Run the evaluation, review failures, and export the results for comparison. Runs use connected services and can incur charges.

Each row is an independent test, not a turn in a shared conversation. Upload scenario 2's set to `Combined IT Support`, not to the policy subagent or the Foundry specialist: the full set needs both capabilities.

These are answer-quality tests, not proof of API use, specialist routing, or voice performance. Inspect activity/traces: scenario 1 must use its knowledge or direct ticket tool; scenario 2 must route policy requests to `IT-Policies`, valid ticket lookups to `Ticket-Handling` and its API tool, and mixed requests to both as appropriate. Clarifications and refused write requests must not invent a status or perform a write. Test follow-up context, unavailable connections, actual tool calls, and Teams audio/latency separately using the scenario guides.

Sources: [Customer Conversation evaluation](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/analytics-agent-evaluation-customer-conversation) and [documented CSV columns and limits](https://learn.microsoft.com/en-us/microsoft-copilot-studio/analytics-agent-evaluation-create#create-a-test-set-file-to-import). The column reference describes the standard harness; the Customer Conversation guide also supports CSV upload but directs makers to its UI template for exact formatting. If your tenant's template differs, use that template and map the two columns before importing.

## Safety and limitations

- Use only made-up information. Do not enable call recording or put secrets or personal data into conversations. Platform transcripts, conversation state, temporary storage, and telemetry retention still apply.
- API access requires a Function key and an allowed network source. Allowed service-tag ranges are shared Microsoft infrastructure, not tenant identity; scenario 2 also permits the Foundry region's AzureCloud range.
- Foundry inbound access remains public, with Entra ID authentication and project RBAC. IP/private-endpoint lockdown is deliberately deferred to keep the PoC simple; see [network boundaries and hardening options](docs/combined-example.md#network-boundaries-and-deferred-foundry-inbound-lockdown).
- Trusted caller identity, real-ticket authorization, and production monitoring controls are not implemented. Do not connect real tickets without designing those controls.
- Do not delete shared resources while either scenario still needs them. See [cleanup and publication](docs/copilot-studio-example.md#cleanup-and-publication).

## Project files

- [Scenario 1 guide](docs/copilot-studio-example.md) and [scenario 2 guide](docs/combined-example.md)
- [Infrastructure](infra/) and [ticket API](src/TicketApi/)
- [API tests](tests/TicketApi.Tests/) and [HTTP request examples](TicketApi.http)
- [OpenAPI specifications](openapi/) and [synthetic knowledge](knowledge/synthetic-it-support.txt)
- [Foundry agent definitions](foundry/) and [combined-example setup script](scripts/Set-CombinedExample.ps1)

Licensed under [MIT](LICENSE).
