---
lab:
  topic: Agentic
  title: 'Optimizing Azure Reliability using Azure SRE Agent'
  description: 'Apply the agentic operations control loop to App Service and Cosmos DB, connect GitHub incident tracking, and configure alert-driven investigations with Azure SRE Agent.'
  level: 300
  Duration: 45 minutes
  islab: true
  primarytopics:
    - Azure
    - GitHub
    - MCP
---

# Optimizing Azure Reliability using Azure SRE Agent

## Exercise scenario

This scenario demonstrates the full agentic operations control loop:

**Detect → Investigate → Explain → Propose → Approve → Execute → Verify**

Which gets applied to a traditional Azure workload architecture using App Service and Cosmos DB. Starting from a successfully running scenario, you simulate a managed identity authorization failure error, resulting in HTTP 500 error messages. By using Azure SRE Agent and Agentic AI concepts, you gain experience in using Azure SRE Agent to investigate, troubleshoot, mitigate the incident. The outcome is having a reliable workload scenario back, at the end of the exercise.

A product catalog API running on **Azure App Service** suddenly begins returning HTTP 500 errors. There was no code deployment, and, crucially, no changes to application settings — the `COSMOS_ACCOUNT_ENDPOINT` value is correct. The App Service uses a **system-assigned managed identity** to authenticate to Azure Cosmos DB via Cosmos DB's built-in data-plane RBAC. You as cloud operator inadvertently disabled this identity. Every request that queries the database now fails with an authentication exception. You rely on Azure SRE Agent to investigate, triage, provide a solution and assist in fixing the problem and restoring the workload to a healthy state.

This is a realistic and increasingly common failure pattern in organizations that have migrated to keyless authentication (managed identity / workload identity). There is no secret to rotate and no connection string to check — the failure lives entirely in the identity and RBAC layer.
## Before you start

Before you can start this exercise, ensure you have:
- Access to an **[Azure Subscription](https://portal.azure.com)** with Contributor permissions. (Get a free Azure account: [https://azure.microsoft.com/free/](https://azure.microsoft.com/free/))
- Access to the **[Azure portal Cloud Shell](https://shell.azure.com)** 
- A **GitHub account** with permission to create a personal lab repository and create and update issues. Pushing a source change is needed only for optional Task 7.
- **SRE Agent Administrator** access for configuring the agent and approving write actions. Task 6 also requires an administrator who can grant **Monitoring Contributor** at subscription scope; arrange this access before the session.

> **Note**: At the time of writing this lab, Azure SRE Agent can only be deployed in *EastUS2*, *SwedenCentral* or *AustraliaEast* Azure Regions. The application workload itself, can be deployed in any given Azure region of choice, supporting the workload scenario within your subscription limits.

> **Note**: The Azure SRE Agent uses Large Language Model and Generative AI agents, which don't require a separate GitHub Copilot or similar Generative AI subscription. Billing occurs through your Azure subscription. For ease of deployment across different platforms, this exercise **suggests to use Azure Cloud Shell**. However, if you want, you can run the scenario deployment from your local development workstation. You need both Azure CLI and Azure Developer CLI installed for this.

### Task 1: Baseline scenario deployment

In this task, you will use Azure Developer CLI to deploy the baseline app API workload in a healthy state. 

1. Log on to the [Azure Portal](https://portal.azure.com) using your Azure admin credentials
2. In the top menu bar, select **Cloud Shell**
3. When it asks for the Shell mode, choose **Bash**
4. From within the terminal view, execute a git clone command, to clone the exercise repo into the Cloud Shell

   ```bash
   git clone https://github.com/MicrosoftLearning/mslearn-devops.git
   ```
5. Next, navigate into the mslearn-devops folder

   ```bash
   cd ./mslearn-devops
   ```
6. **Run** the following command to start the Azure resources deployment together with the sample API app deployment 

   ```bash
   cd ./sre-agent-src
   azd up
   ```

7. You are prompted for a **unique environment name**. Enter **srelab**
8. You are then prompted for your Azure subscription(s). Select the **subscription** you want to use for this deployment
9. You are prompted for the **Azure region**. Select an Azure region of your choice which support the workload scenario
10. The deployment starts packaging the application, as well provision the Azure resources
11. **Wait** for the azd deployment to complete. you see a message **SUCCESS: Your up workflow to provision and deploy to Azure completed in x minutes x seconds.**

    > **Note**: The scenario deployment could take 8-10 minutes on average

    > **Note**: if the deployment should fail because of regional quota limits, run 'azd down --purge --force', which will delete the resource group and all resources within. Once complete, run 'azd environment new', give a new environment name, followed by 'azd up'. To then select a different Azure region.

12. Once azd deployment is complete, you can **close Azure Cloud Shell**
13. From the Azure Portal, navigate to the new Resource Group that got created **rg-srelab** and validate the resources within (WebApp, Cosmos DB, Log Analytics workspace and a few other).
14. Select the App Service **app-%uniquestring%**. From the **Overview** blade, navigate to **Default domain** and select the **azurewebsites.net** URL. 
15. This opens the web app API in the browser, showing **Catalog API is running**, together with different API links

    ```
    - GET /health - service and Cosmos connectivity check
    - GET /products - list products
    - GET /orders - list orders
    - Swagger UI - interactive API explorer
    - OpenAPI JSON - API schema
    ```

16. Select **GET /health**; this results in a json message similar to this:

    ```json
    {"status":"healthy","timestamp":"2026-03-14T04:22:59.8100086Z"}
    ```

17. Return to the API home page, and select **GET /products**. This shows a list of products in json format, similar to this:

    ```json
    [{"id":"f8182df5-ee0e-4d72-ad96-2319a0cbe91d","name":"Wireless Keyboard","category":"Electronics","description":"Ergonomic wireless keyboard with backlight","price":79.99,"stock":150},{"id":"41ca5862-a661-4758-93c1-30b2e41137b4","name":"USB-C Monitor","category":"Electronics",
    ...}]
    ```

18. Return to the API home page and select **GET /orders**. Verify that it returns four sample orders in JSON format.

19. This **confirms** the app is running healthy. On a fresh deployment, expect eight products and four orders. The deployment provisions both Cosmos DB containers: `products` (partition key `/category`) and `orders` (partition key `/customerId`). The app uses managed identity only for data access, validates both containers, and seeds them if empty. Startup initialization failures are retried on subsequent database requests, including `/health`; the health endpoint returns HTTP 503 if initialization or access to either container fails.

### Task 2: Simulate a failure

With the app API workload running healthy, you are ready to break the application and simulate a failure. 

1. Navigate to the **App Service**
2. Navigate to **Settings** and select **Identity**
3. Notice the App Service is configured with a **System-Assigned Managed Identity**
4. Select the **Status** toggle button, to switch it off
5. **Save** the changes
6. **Confirm** the popup message *disable system assigned managed identity** by selecting **Yes**
7. From the **App Service Overview** topic, select **Restart** to restart the web app
8. Once restarted, connect to the **web API URL** and select **GET /products**
9. This will result in an error message **Page isn't working**

### Task 3: Deploy Azure SRE Agent

In this task, you will use go through the Azure SRE Agent initial setup and configuration of context. 

1. **Browse** to the [Azure SRE Agent Portal](https://sre.azure.com) in a new browser tab

2. Select **Create Agent**
3. Provide the following information in the **Create agent** window:
   - Subscription: **Your Azure Subscription**
   - Resource Group: **rg-srelab**
   - Agent name: **srelabagent**
   - Region: **Azure region of choice**
   - Application Insights: **Use existing** / **appi-%uniquestring%**
4. Select **Next** and review the information
5. Select **Create** and wait for the SRE Agent deployment to complete successfully

   > **Note**: This task should take only a few minutes

6. Once you get notified about "Deployment succeeded", select **Set up your agent**
7. This brings you to the **More context. Better investigations** page. This is where yo add more context to the SRE agent.
8. Select **Azure Resources**
9. From the **Add Azure resources** popup window, select **Choose resource groups**
10. Select **Next**
11. Select **rg-srelab**
12. Select **Next**
13. Validate **Permission level** = **Reader**
14. Select **Add Resource Group**
15. Wait for the **Granting Permissions** step to complete successfully
16. Back in the **context** page, select **Done and go to agent**

> **Note**: Start with Azure resource context for this investigation. In Task 5, you add source code and DevOps context to investigate a different failure pattern.

### Task 4: Using Azure SRE Agent to investigate, triage, troubleshoot and mitigate reliability

In this task, you use the deployed SRE Agent as the AI assistant to investigate the outage, verify, reason and suggest a solution. You will then use human-in-the-loop approval to allow Azure SRE Agent to run Azure CLI commands to restore the API to a healthy state.

1. From the **Azure SRE Agent / srelabagent** page, you are greated with a **welcome message** *Hey <account>, let's get to know each other*
2. Also notice several **az cli** commands the agent executed, to get insights on the resource group and resources context
3. The agent collected context information and provides you with a summary, similar to below example:

   ```
   Hey there, System Administrator! I'm your Azure SRE Agent — I help with incident response, debugging, monitoring, and keeping your services running smoothly.

   I've already poked around your Azure subscription and here's what I see in rg-srelab (East US 2):

   - Web App: app-rcfylfyxlqkau on an App Service Plan
   - Cosmos DB: cosmos-rcfylfyxlqkau
   - Application Insights: appi-rcfylfyxlqkau with smart detection enabled
   - Log Analytics Workspace: log-rcfylfyxlqkau
   - Metric Alerts set up for CPU, HTTP 5xx, response time, and dependency failures — nice, you've got monitoring covered!
   No code repos connected yet, and this is a fresh start for our knowledge base — so I'm a blank slate ready to learn.

   I'd love to understand how all of this fits together. To start — what's your role on the team, and what does this service do? Is this a production workload, a lab environment, something you're building out? And is it just you, or is there a broader team?
   ```

4. In the chat prompt field, enter the following prompt:
   ```
   Hi srelabagent. I am a cloud operator for my company. Can you investigate the outage of the web app
   ```

5. The srelabagent gets triggered and triggers different **az cli commands** to start the investigation by **executing webapp show**

   The az cli commands look similar to this:

   ```
   az webapp show -g rg-srelab -n app-rcfylfyxlqkau --subscription 498ab842-<redacted> --query "{state:state, defaultHostName:defaultHostName, kind:kind, httpsOnly:httpsOnly, enabled:enabled, availabilityState:availabilityState, runtime:siteConfig.linuxFxVersion, alwaysOn:siteConfig.alwaysOn}" -o json
   ```

6. Srelabagent asks you for a confirmation to execute this az cli command
7. Select **Grant permissions**
8. **Repeat** for the **executing webapp log** step
9. Srelabagent starts the investigation by reporting **different stages**

   - verifying app health status
   - starting azure resource
   - executing monitor alert
   - activating specialized skill
   - handling unavailable specialized tools
   - starting azure resource

   > **Note**: Generative AI is non-determenistic, which means that each agent execution could be slightly different, using different steps, running different az cli commands,... depending on the workload, the outage cause or other. The mentioned steps are examples, so you can become familiar with the reasoning process of the SRE agent, from investigate, collecting and inspecting logs to determine possible mitigation steps.

10. After several investigative steps, srelabagent should detect **HTTP Error 403** (or **HTTP 503 or 500 would also be possible** from App Insights, followed by a new sequence of **az cli commands** to dig in further

11. After this sequence of investigation, it should detect the **authentication flow**, by reporting COSMOS_ACCOUNT_ENDPOINT and validating if the app is using Managed Identity or keys or connection strings.

12. Next, it reports back **Major finding: the webapp has NO managed identity**, as well as confirming the **root cause** of the problem being a missing identity. The response looks like below example:

    ---
    **Root Cause: Missing Managed Identity**

    `Azure.Identity.CredentialUnavailableException` — the web app has no Managed Identity assigned (identity: null), but the code uses DefaultAzureCredential to authenticate to Cosmos DB.

    **Evidence**

    | Signal | Finding |
    |--------|---------|
    | App Settings | COSMOS_ACCOUNT_ENDPOINT set, but no key — app expects Managed Identity auth |
    | Dependencies | GET /metadata/identity/oauth2/token to 169.254.169.254 → Failing |
    | Exceptions | CredentialUnavailableException — "No response received from the managed identity endpoint" |
    | GET / (home page) | 200 OK (no Cosmos dependency) |
    | GET /health | 503 Unhealthy — Cosmos connectivity check fails |
    | GET /orders | 500 Internal Server Error |
    | GET /products | 500 Internal Server Error |
    | Identity | null — no system or user-assigned identity |

    **What Happened**

    The app is designed to use Managed Identity to authenticate to Cosmos DB (via DefaultAzureCredential). The identity was either never assigned or was removed. Without it, every Cosmos DB operation fails, causing all data endpoints to return 500s.

    **Mitigation (2 steps)**

    Step 1 — Enable System-Assigned Managed Identity on the web app:

    `az webapp identity assign -g rg-srelab -n app-rcfylfyxlqkau --subscription 498ab842-<redacted> `

    Step 2 — Grant the new identity the "Cosmos DB Built-in Data Contributor" role (role ID 00000000-0000-0000-0000-000000000002):

    `az cosmosdb sql role assignment create --account-name cosmos-rcfylfyxlqkau -g rg-srelab \
      --role-definition-id 00000000-0000-0000-0000-000000000002 \
      --principal-id <principalId-from-step-1> \
      --scope /subscriptions/498ab842-<redacted>/resourceGroups/rg-srelab/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-rcfylfyxlqkau \
      --subscription 498ab842-<redacted>
    `

    ---

13. **Inspect** the level of detail of the investigation, followed by a detailed overview of evidence, together with detailed steps on how to mitigate the problem. This is the true power of SRE Agent

14. Srelabagent prompts you **would you like me to execute these mitigation steps**. In the chat field, respond with:

    ```
    Yes, go ahead and assist me with fixing this problem using the described steps
    ```

15. Srelabagent creates a **todo list** of steps, showing the **az cli** command it needs to execute. The first step is **enabling system-assigned managed identity for the web app**

    `az webapp identity assign --name app-rcfylfyxlqkau --resource-group rg-srelab --subscription 498ab842-<redacted>`

16. **You are prompted to grant approval**

    > **Note**: This approach is known as **human-in-the-loop**, guaranteeing that the AI Agent needs human oversight and approval before executing tasks

17. Select **Approve action**

18. Next, it moves to **step 2: assigning "Cosmos DB Built-in Data Contributor**, and prompting again for your approval. 

    `az cosmosdb sql role assignment create --account-name cosmos-rcfylfyxlqkau --resource-group rg-srelab --subscription 498ab842-<redacted> --role-definition-id 00000000-0000-0000-0000-000000000002 --principal-id 7adba2f1-dfb4-4cdb-b8d4-a89e2271aaea --scope /subscriptions/498ab842-<redacted>/resourceGroups/rg-srelab/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-rcfylfyxlqkau`

19. Select **Approve action**

20. Next, it continues with **step 3: restarting the app and verifying**,again asking for your approval.

    `az webapp restart --name app-rcfylfyxlqkau --resource-group rg-srelab --subscription 498ab842-<redacted>`

21. Select **Approve action**

22. Srelabagent will confirm the restart step, followed by a validation of the app's health endpoint and data endpoint.

23. Last, Srelabagent confirms the **issue as resolved**, with an overview table of its observation and findings. Similar to below example:

    | Step | Action | Result |
    | ---- | ------ | ------ |
    | 1 | Enabled system-assigned managed identity on the web app | Principal ID: 7adba2f1-dfb4-4cdb-b8d4-a89e2271aaea |
    | 2 | Assigned Cosmos DB Built-in Data Contributor role to the identity | RBAC role assignment created on the Cosmos DB account |
    | 3 | Restarted the app and verified | /health → healthy, /products → 200 OK (8 products returned) |

24. From the **Azure portal**, navigate to the **App Service / Overview / Default domain** and select the **web app URL**, to open the web app API in the browser

25. The page should load successfully

26. Select **GET /products**, which should look the product details in json format, **confirming the app's reliability is restored and working successfully** 

### Task 5: Connect source code and validate GitHub incident tracking

In this task, you connect the API source code to Azure SRE Agent and validate that the agent can create and update a GitHub issue. The issue is an incident record, not an incident trigger: Azure Monitor or your chat prompt starts the investigation. No GitHub Actions configuration is required.

1. **Confirm** that Tasks 1-4 are complete. Open `GET /health`, `GET /products` and `GET /orders`. All three should return HTTP 200, with `status: healthy` from `/health`. Do not continue while the identity incident is unresolved.
2. In **GitHub**, create a **fork** of [MicrosoftLearning/mslearn-devops](https://github.com/MicrosoftLearning/mslearn-devops) in your own account. Under **Settings / General / Features**, enable **Issues** if it is disabled. Use this fork for lab incident records, not the MicrosoftLearning repository.
3. In **Azure SRE Agent / srelabagent**, navigate to **Build + setup / Context / Code access**, select **GitHub**, then select **Add repository**.
4. Choose **OAuth**, sign in, and authorize access to your fork. Select your fork's repository, then **Save**. Wait for its connection and sync status to be successful. The connected account needs source read access and permission to create, comment on and update issues in your fork.

   > **Note**: The **Code access** connection supports both source context and GitHub issue operations when its account or token has the required permissions.

5. Set the investigation chat's run mode to **Review**. Enter the following prompt, replacing `<YOUR-GITHUB-USER>`:

   ```text
   This is a disposable lab, not production. Our catalog API is the App Service
   in rg-srelab and its source is <YOUR-GITHUB-USER>/mslearn-devops under
   sre-agent-src/src/CatalogApi. Read CosmosDbService.cs and explain the /orders
   query and managed identity authentication. List recent issues in this fork.
   Do not modify code, Azure resources or issues yet.
   ```

6. **Inspect** the response. The agent should identify the orders query and list issues, or confirm that the fork has no issues. Resolve repository read or issue access failures before proceeding.
7. Validate the **write path** with this prompt:

   ```text
   Create one issue in <YOUR-GITHUB-USER>/mslearn-devops titled
   "[SRE lab validation] Incident tracking connectivity check".
   Its body must state that this is a Code access connection test, there is no active incident,
   and no Azure changes are required. Use only a title and body; do not add labels
   or assignees. Show the proposed action for approval and return the created URL.
   ```

8. **Review** the target repository and content, then **approve** the action. Open the returned URL in GitHub and verify that the issue actually exists with the expected title and body. A generated issue draft or chat confirmation alone is not sufficient.
9. Ask the agent to add a comment **Code access validation succeeded; no outage was simulated**, then close that same test issue. Approve the proposed updates and verify the comment and **Closed** state in GitHub.

> **Note**: This preflight proves issue creation and updates through **SRE Agent's Code access connection**, rather than through a separate GitHub CLI login. If either operation fails, resolve the connected account's permissions or approval settings before continuing. 

### Task 6: Configure and validate alert-driven investigation

In this task, you configure **Azure Monitor incident integration**, **custom agents**, and **response plans**, then validate the configuration with a temporary application setting change. You generate a bounded set of HTTP 500 responses, verify alert-driven investigation, and restore the healthy application without deploying code or changing identities. If subscription-level monitoring permissions are not available, obtain administrator assistance before continuing.

1. In **Azure SRE Agent**, select **Incidents / Connect an incident platform**, choose **Azure Monitor**, and complete the wizard with your administrator.
2. **Validate** that the agent's managed identity has the required **Monitoring Contributor** assignment on the subscription being scanned. This scanner permission is broader than the workload's resource-group Reader access; use a lab subscription or obtain explicit administrator approval.
3. Navigate to **Build + setup / Workflows / Agent Canvas** (shown as **Builder / Agent Canvas** in some portal versions). Select **Create / Custom Agent**.
4. Name the agent **catalog-incident-investigator**. For **Instructions**, enter:

   ```text
   Investigate HTTP 5xx alerts only for the catalog App Service in rg-srelab.
   Check /health, /products and /orders separately. Correlate Application Insights
   exceptions and failed dependencies with source in <YOUR-GITHUB-USER>/mslearn-devops.
   Read CosmosDbService.cs and compare the configured container names with the
   existing Cosmos DB containers before proposing a fix.
   Report evidence, impact and a mitigation for approval. Search for an existing
   issue for this incident before proposing a new one. Request approval before
   creating or updating its GitHub issue. The operator restores any approved
   application setting changes in the Azure portal.
   Never delete containers, change data, enable key authentication or broaden RBAC.
   ```

5. Replace `<YOUR-GITHUB-USER>`, then ensure the following **Built-in tools** are available to the custom agent. Use the exact names in the tool picker:

   | Category | Tool | Purpose in this exercise |
   | -------- | ---- | ------------------------ |
   | Azure Operation | **GetArmResourceAsJson** | Inspect the App Service and Cosmos DB resource configuration |
   | Azure Operation | **RunAzCliReadCommands** | Read resource state, identity assignments and recent configuration changes |
   | Log Query | **QueryAppInsightsByResourceId** | Query API requests, exceptions and failed dependencies in the lab Application Insights resource |
   | Log Query | **QueryLogAnalyticsByResourceId** | Query telemetry in the lab Log Analytics workspace |
   | Log Query | **ListAvailableMetrics** | Discover the App Service's available metrics |
   | Log Query | **GetMetricTimeSeriesElementsForAzureResource** | Inspect HTTP 5xx metrics around the incident time |
   | DevOps | **FetchGithubIssues** | Find an existing incident issue before creating a duplicate |
   | DevOps | **FetchGithubIssue** | Read the incident issue and verify its state |
   | DevOps | **FetchGithubIssueComments** | Read the investigation and mitigation history |
   | DevOps | **CreateGithubIssue** | Create the incident record with approval |
   | DevOps | **CreateGithubIssueComment** | Record evidence, mitigation approval and recovery results |
   | DevOps | **UpdateGithubIssue** | Update the incident details and close the issue after recovery verification |

   **Save** the custom agent. In the **Test playground**, ask it to inspect the lab App Service, query requests and exceptions from the last 15 minutes, and list issues in your fork without making changes. Verify that the tool cards show the selected resource-read, telemetry-query and issue-read tools returning results for your lab resources and repository. A successful query with no recent exceptions is valid; a permission or tool-availability error must be resolved before continuing.
6. Select **Incidents / Triggers & response plans / Create a response plan**. Name it **catalog-http5xx**, select **Severity = Sev2 / Warning**, and set **Title contains** to the exact lab HTTP alert rule name, **alert-http5xx-%uniquestring%**. Select **catalog-incident-investigator** as the response subagent.
7. Explicitly select **Review**, not Autonomous, for the autonomy level. **Save** and enable the plan. If an existing quickstart plan overlaps this filter, turn that plan off for the exercise and record its previous state.
8. In **Azure portal / Monitor / Alerts / Alert rules**, inspect the existing **alert-http5xx-%uniquestring%** rule. It evaluates every minute and fires when total HTTP 5xx responses are **greater than 10** over **5 minutes**. Keep the existing threshold. Confirm the connector is connected and the response plan is enabled in **Review** mode. 

   > **Note**: Azure Monitor alert ingestion uses a scanner; an action group is not required for this integration. Confirm that the alert actually fires before expecting an SRE Agent incident. Scanning and telemetry ingestion introduce latency, and repeated alerts may be consolidated into one thread. See [Azure Monitor alerts](https://learn.microsoft.com/azure/sre-agent/azure-monitor-alerts) and [Incident response plans](https://learn.microsoft.com/azure/sre-agent/incident-response-plans).

9. **Confirm** that `/health`, `/products` and `/orders` are healthy before starting the test. Use only the disposable lab App Service in **rg-srelab**.
10. In the **Azure portal**, open the lab **App Service / Settings / Environment variables**. Find **COSMOS_ORDERS_CONTAINER_NAME** and **record its current value**, normally **orders**. Change it to **srelab-missing-orders**, a container name that does not exist in the lab database, and **Apply** the change. Wait for the app to restart.

    > **Note**: This simulates an application configuration failure, not a Cosmos DB outage. Do not create or delete any containers, disable the managed identity, or change RBAC. Keep the original setting value so you can restore it even if the investigation fails. If the setting was absent, add it for the test and remove it during recovery.

11. From **App Service / Overview / Default domain**, open the API and select **GET /orders**. Confirm that it returns **HTTP 500**. Both `/products` and `/orders` may fail because initialization validates both containers; `/health` should return **HTTP 503**. The home page can still return HTTP 200.
12. In **Azure Cloud Shell / Bash**, set `APP_URL` to the App Service's default domain, including `https://` and without a trailing slash. Generate **20** requests, then stop:

    ```bash
    APP_URL="https://<YOUR-APP-DEFAULT-DOMAIN>"
    for i in $(seq 1 20); do
      curl -sS --max-time 10 -o /dev/null \
        -w "HTTP %{http_code}\n" "$APP_URL/orders"
      sleep 2
    done
    ```

    **Validate** that the requests return HTTP 500. Twenty failing requests exceed the alert's **greater than 10** threshold within the **5-minute** window. If requests return another status or a connection error, inspect the application state before repeating the bounded test.

13. Wait a few minutes, then navigate to **Azure portal / Monitor / Alerts**. Find **alert-http5xx-%uniquestring%** for the lab App Service and verify its **Monitor condition** is **Fired**. Record the alert time.
14. In **Azure SRE Agent / Incidents**, open the investigation for that alert. Verify that it uses **catalog-incident-investigator** through the **catalog-http5xx** response plan. Review the endpoint, telemetry and configuration evidence. The investigation should distinguish the missing configured container from the earlier managed identity failure.

## Summary

In this exercise, you applied traditional SRE principles to validate the reliability of a web app workload. You learned how to deploy Azure SRE Agent, and how to configure agent context. Next, you used natural language prompts, to trigger the agent. Using AI skills, in combination with **human-in-the-loop** approvals, Azure SRE Agent assisted with the root-cause investigation and analysis, as well as running the necessary steps to **mitigate** the problem. All this with detailed feedback.

You then extended the control loop into **agentic SRE**: you connected repository context, validated GitHub issue creation and updates, and configured Azure Monitor incident routing to a custom agent in Review mode. You tested the routing with a temporary container-name setting change, verified the fired alert and custom-agent investigation, and restored and verified the healthy application.
