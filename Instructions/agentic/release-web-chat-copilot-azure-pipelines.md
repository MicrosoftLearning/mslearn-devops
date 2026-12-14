---
lab:
  topic: Agentic
  title: "Deploy Web then Chat with Copilot-assisted Azure Pipelines"
  description: Use precreated CI and Copilot to configure multistage Web and Chat deployment.
  level: 400
  duration: 45 minutes
  islab: true
  primarytopics:
    - Azure DevOps
    - Azure Pipelines
    - Azure
    - GitHub Copilot
    - Agentic DevOps
---

# Deploy Web then Chat with Copilot-assisted Azure Pipelines

## Exercise scenario

EShopOnWebDN11 is a sample retail application with a .NET 11 Web storefront
for browsing a product catalog. Its separate, containerized ChatApi service
uses a model deployed in Microsoft Foundry to answer customer questions and
recommend products from that catalog.

Use the supplied CI pipeline to deploy EShopOnWebDN11 infrastructure,
deploy Web to Azure App Service, then approve and deploy Chat to Azure
Container Apps. No previous lab is required.

## Before you start

You need:

- Azure DevOps permissions to create a private project and administer its
  pipelines, service connections and environments.
- Git, VS Code, Azure CLI, PowerShell 7.4 or later and Copilot Chat/Agent access.
- Available Ubuntu hosted-agent capacity.
- An Azure subscription with a dedicated empty resource group, or permission
  to create one. You create or select this group in Task 3.
- B1 App Service, Container Apps and Foundry model quota in the chosen regions.
- Your account must have **Contributor** and **Role Based Access Control
  Administrator**, or **Owner**, on the lab resource group, plus Microsoft
  Entra permissions to create app registrations and service principals.
  Subscription-wide Owner access is not required for the manual setup.
- Permission to configure and approve the Chat environment using your Azure
  DevOps account.

This lab uses **OIDC workload identity federation with Microsoft Entra ID**.
The pipeline authenticates as a dedicated service principal without a client
secret. OIDC is the authentication method; the service principal is the identity.

In Task 3, you create and record:

- **Service connection name**: used by Azure Pipelines to authenticate to Azure.
- **Deployment service principal object ID**: printed by Azure CLI and also
  available in Microsoft Entra **Enterprise applications**, used for Azure
  role assignments.
- **Chat API application/client ID**: from a separate Microsoft Entra app
  registration, used to identify the Chat API when Web requests access tokens.

These names and IDs are configuration values, not secrets. Do not create or
store client secrets in YAML or Copilot prompts. Use only dedicated lab resources.

## Part 1: Prepare the supplied pipeline

## Task 1: Import the sample into Azure Repos and clone it locally

The lab guide stays in **mslearn-devops**. Import the separate application
repository into Azure Repos, then clone it for all source edits and pipeline
runs in this lab.

1. In **Azure DevOps in your browser**, create a private project named
   **eshop-release-ado-lab** with **Git** as the version control system.
1. Open **Repos > Files**. In the empty repository, select **Import** under
   **Import a repository**.
1. Select **Git** as the source type, enter
   `https://github.com/MicrosoftLearning/EShopOnWebDN11.git` as the **Clone URL**,
   and select **Import**. Wait for the import to finish.
1. In **Repos > Branches**, confirm `main` is the default branch; set it as
   default if needed. In **Repos > Files**, check `eShopOnWeb.sln`, `src`,
   `infra` and `.ado` are at the repository root.
1. Select **Clone** and copy the repository's **HTTPS** URL.
1. Open a **PowerShell** terminal and navigate to an unused parent directory.
   Replace `YOUR-REPOSITORY-HTTPS-URL` with the Azure Repos URL and run the
   following commands. The final command opens the cloned repository in
   **VS Code**:

   ```powershell
   git clone --branch main --single-branch YOUR-REPOSITORY-HTTPS-URL eshop-release-ado-lab
   Set-Location eshop-release-ado-lab
   code .
   ```
**Expected result:** The sample is imported into your Azure Repos repository
and cloned locally, with the lab repository open in VS Code.

## Task 2: Copy the precreated CI pipeline

The supplied YAML contains CI, Infrastructure and CD stages. CI builds, tests
and packages Web and Chat, including the Docker image, as the **Course**
artifact. The `deploy` parameter controls Azure deployment and is off by
default. Copy the pipeline now, configure access in the next task, then run
CI only. You will split CD into Web and Chat later.

1. In the **VS Code terminal**, run:

   ```powershell
   New-Item -ItemType Directory -Path .ado -Force | Out-Null
   Copy-Item .ado\eshoponweb-chat-cicd.yml .ado\eshoponweb-release-lab.yml
   git add -- .ado\eshoponweb-release-lab.yml
   git --no-pager diff --cached
   git commit -m "Add supplied release pipeline"
   git push origin main
   ```

**Expected result:** The supplied pipeline file is committed to your repository.

## Task 3: Configure and run the supplied pipeline

### Prepare the lab resource group and check your access

1. In **Azure Portal > Resource groups**, choose the dedicated resource group
   provided by your lab. If none is provided, select **Create**, choose your
   subscription, enter a name such as `rg-eshop-release-lab01`, select a region
   with the required quota, and complete **Review + create > Create**.
1. Open the group. Confirm it is dedicated to this lab and contains no
   application resources. Record its **Resource group name** and
   **Subscription ID**. In **Subscriptions > your subscription > Properties**,
   also record the **Subscription name** and **Directory (tenant) ID**.
1. In the resource group's **Access control (IAM) > Check access > View my
   access**, check your active role assignments, including inherited ones.
   Your account needs:

   | Role on the lab resource group | Purpose |
   |---|---|
   | **Contributor** | Manage lab resources |
   | **Role Based Access Control Administrator** | Assign the deployment identity's roles |

   **Owner** on this group also covers both requirements. Subscription-wide
   Owner access is not necessary. If permissions are missing or an assignment
   condition prevents granting the roles below, ask your lab administrator to
   resolve access before continuing.

**Expected result:** The lab resource group exists and your account can manage
its resources and assign its Azure roles.

### Create the deployment identity and grant resource-group access

Create the identity before the service connection so that both its app
registration and service principal exist. The service principal is the entry
shown under Microsoft Entra **Enterprise applications**.

1. In a **VS Code PowerShell terminal**, replace the placeholders below with
   the tenant and subscription IDs recorded above, and a unique deployment
   identity name such as `eshop-release-deploy-lab01`. Then run:

   ```powershell
   $ErrorActionPreference = 'Stop'
   $PSNativeCommandUseErrorActionPreference = $true
   $tenantId = "YOUR-TENANT-ID"
   $subscriptionId = "YOUR-SUBSCRIPTION-ID"
   $deploymentIdentityName = "YOUR-DEPLOYMENT-IDENTITY-NAME"
   az login --tenant $tenantId
   az account set --subscription $subscriptionId
   $deploymentClientId = az ad sp create-for-rbac --name $deploymentIdentityName --create-password false --query appId --output tsv
   az ad sp show --id $deploymentClientId --query "{Name:displayName,ClientId:appId,ServicePrincipalObjectId:id}" --output table
   ```

   This creates an app registration and its service principal without a client
   secret or Azure role assignments. Run creation once. If a command fails,
   resolve the reported error before continuing; do not rerun creation if the
   identity was already created.
1. Record the printed **ClientId** for the service connection and
   **ServicePrincipalObjectId** for the pipeline's `deploymentPrincipalId`.
   These are different IDs. Do not use the app registration's object ID.
1. In **Azure Portal > Resource groups > your lab group > Access control (IAM) >
   Add > Add role assignment** > Privileged administrator roles, choose **Contributor**.
1. Under **Members**, choose **User, group, or service principal > Select
   members**. Search using the unique deployment identity name you specified
   in `$deploymentIdentityName`. Select the
   matching service principal, click **Select**, and complete
   **Review + assign**.
1. Repeat the assignment for **Role Based Access Control Administrator**, using
   the same deployment identity and lab resource group. Under Add Role assignment > Conditions
   , specify **Allow user to assign all roles (highly privileged) **. 
   This role lets the    infrastructure deployment assign access to application identities.
1. Open **Role assignments** and confirm the deployment identity has both roles
   at **This resource** scope. Do not grant it subscription-wide roles or Owner.

**Expected result:** The deployment identity exists and has both required roles
on the lab resource group before you create the service connection.

### Create the OIDC service connection

1. In **Azure DevOps > Project settings > Service connections**, select
   **New service connection > Azure Resource Manager > Next**.
1. Select **App registration or Managed identity (manual)** and
   **Workload identity federation** as the credential type.
1. In **Basics**, name the connection **eshop-release-azure**, select
   **Azure Cloud**, and enter the lab **Directory (tenant) ID**. Select **Next**.
1. In **App registration details**, set **Scope level** to **Subscription** and
   enter the recorded **Subscription ID** and **Subscription name**.
   This form does not offer a resource-group scope. Selecting **Subscription**
   does not grant subscription-wide access: the identity's Azure role
   assignments restrict its access to the dedicated lab resource group.
1. Under **Authentication**, enter the deployment identity's **ClientId** as
   **Application (client) ID**. Leave **Grant access permission to all
   pipelines** unchecked.
1. Copy the generated **Issuer** and **Subject identifier**, then select
   **Keep as draft**. Use these exact values in the next steps; do not construct
   them from the organization, project, or connection name.
1. In **Azure Portal > Microsoft Entra ID > App registrations > All
   applications**, open the deployment app registration matching that
   **ClientId**. Do not open the separate Chat API registration.
1. Select **Certificates & secrets > Federated credentials > Add credential**.
   Choose **Other issuer** and, if prompted for a type, **Explicit subject
   identifier**. Enter:

   | Field | Value |
   |---|---|
   | **Issuer** | Exact issuer copied from Azure DevOps |
   | **Subject identifier** | Exact subject copied from Azure DevOps |
   | **Name** | `eshop-release-azure` |
   | **Audience** | `api://AzureADTokenExchange` |

   Select **Add** or **Save**. Do not add a client secret.
1. Return to the draft service connection in Azure DevOps, select **Finish
   setup**, then **Verify and save**. If verification fails, resolve the
   reported error before continuing.

**Expected result:** The saved **eshop-release-azure** service connection uses
workload identity federation with the deployment identity, which has access only
to the lab resource group.

### Register the Chat API in Microsoft Entra ID

1. Return to the same **VS Code PowerShell terminal** at the cloned repository
   root. Reuse the variables and Azure sign-in from the deployment identity
   setup. Replace the placeholder below with a unique Chat API registration
   name using letters, numbers and hyphens, such as `eshop-chat-api-lab01`,
   then run:

   ```powershell
   $registrationName = "YOUR-CHAT-API-REGISTRATION-NAME"
   .\scripts\New-ChatApiRegistration.ps1 -DisplayName $registrationName -TenantId $tenantId
   ```

   The supplied helper creates your single-tenant Chat API registration,
   configures v2 access tokens and creates its service principal. It does not
   create a client secret. Run it once, not on every pipeline execution.
1. In **Azure Portal > Microsoft Entra ID > App registrations > All applications**,
   open the registration using the name you entered. Under **Overview**, check
   that its **Application (client) ID** matches the helper's printed
   **CHAT_API_CLIENT_ID**.
1. Use that client ID for the pipeline's `chatApiClientId` value in the next
   section. Do not use the deployment identity's client ID. If setup fails after
   creating the registration, correct the reported error and finish configuring
   that registration rather than rerunning the helper and creating another.

### Configure and run the pipeline

1. Back in **VS Code**, open `.ado/eshoponweb-release-lab.yml`, the copy created
   in Task 2. In its existing
   top-level `variables` section, replace the values listed below and save:

   | Variable | Value to enter |
   |---|---|
   | `azureServiceConnection` | `eshop-release-azure` |
   | `resourceGroup` | Dedicated lab resource-group name |
   | `location` | Hosting region with B1 and Container Apps quota |
   | `foundryLocation` | Region with model quota |
   | `chatApiClientId` | Separate Chat API registration's Application (client) ID |
   | `deploymentPrincipalId` | Deployment Enterprise application's Object ID |
   | `foundryDeploymentName` | Approved model deployment name, such as `gpt-5.4-mini` |

1. In the same YAML file, find the CI `pwsh` step named **Test, audit, validate
   Bicep and package both apps and tested image**. Confirm it has the `env`
   mapping shown below. The supplied template includes it; if you copied an
   older version, add it. Keep `env` at the same indentation level as
   `displayName`, not inside the PowerShell script:

   ```yaml
    - pwsh: |
        & "$(sampleRoot)/scripts/Build-Course.ps1" -ArtifactRoot "$(Build.ArtifactStagingDirectory)/Course" -SourceVersion "$(Build.SourceVersion)" -BuildChatImage
      displayName: Test, audit, validate Bicep and package both apps and tested image
      env:
        VSTestTestCaseFilter: 'FullyQualifiedName!~Microsoft.eShopWeb.FunctionalTests.Web.Chat.CatalogChatTests.TracesCompletedAndFailedAnswersEvenWhenHttpReturns200'
   ```

   This lab-only filter excludes the two cases of one telemetry test affected
   by a stream-completion/cancellation race. All other tests, vulnerability
   auditing, Bicep validation and artifact/container packaging remain enabled.
   Do not remove the build step or modify the shared build script. When Copilot
   modifies deployment stages later, preserve this configured CI step.

1. In **Azure DevOps > Pipelines > Environments**, select **New environment**.
   Enter **Training** as the name, select **None** under **Resource**, and
   select **Create**. Repeat to create **Training-Chat**, also with **Resource**
   set to **None**.

   These environments track deployments and control pipeline access. Web uses
   **Training** without an approval check; Chat uses **Training-Chat** with an
   approval check so that Web can deploy before you approve Chat.
   **Resource: None** is appropriate because the pipeline deploys through the
   Azure service connection, not an environment's registered VM or Kubernetes
   resource.
1. Open **Training-Chat > Approvals and checks**, select **+ > Approvals**,
   add your Azure DevOps account as the approver, and keep **Allow approvers
   to approve their own runs** enabled for this lab. Select **Create**.
   Leave **Training** without an approval check.
1. Back in the **VS Code terminal**, commit the configured values:

   ```powershell
   git add -- .ado\eshoponweb-release-lab.yml
   git --no-pager diff --cached
   git commit -m "Configure lab deployment targets"
   git push origin main
   ```

1. In **Azure DevOps > Pipelines > New pipeline**, select **Azure Repos Git**,
   the lab repository, then **Existing Azure Pipelines YAML file**.
   Choose `main` and `/.ado/eshoponweb-release-lab.yml`.
1. Select **Save and run** (or **Run**, if shown). The supplied YAML sets the
   `deploy` parameter to `false` by default, so this initial run performs CI
   only; the pipeline creation flow might not show a parameter checkbox.
   Name the pipeline **eshoponweb-release-lab**.
   If resource permission is requested, authorize the named service connection
   for this pipeline only, then resume. If you need to rerun, select
   **Run pipeline** and leave the `deploy` parameter checkbox unchecked
   (`false`) so deployment stages remain skipped.
1. Under **Pipelines > Environments**, restrict **Training** and
   **Training-Chat** pipeline access to **eshoponweb-release-lab**.
1. Open the CI run. Check it succeeds, **Course** is published and deployment
   stages are skipped.

**Expected result:** Supplied CI passes. Microsoft Entra OIDC authentication,
the Chat API registration, deployment values and Chat approval are configured.

## Part 2: Deploy Web and Chat

## Task 4: Create Web and Chat stages with Copilot

You will ask Copilot to propose YAML, review it, then use Agent mode to apply
it. The final Source Control check verifies those edits; it is not another
code-generation or script-insertion step.

1. Back in **VS Code's terminal**, create a Git branch:

   ```powershell
   git switch -c feature/web-then-chat
   git branch --show-current
   ```

   Check the output is `feature/web-then-chat`.
1. Open **Copilot Chat** and select **Ask** mode. Attach the lab YAML,
   `scripts/Deploy-Course.ps1` and
   `infra/chat-foundation.bicep`. Send this first prompt:

   ```text
   Propose changes only to .ado/eshoponweb-release-lab.yml.
   Keep supplied CI unchanged and preserve Infrastructure's existing steps.
   Replace CD with Web and Chat stages: CI -> Infrastructure -> Web -> Chat.
   Require successful predecessors, deploy=true and main only; block PR deployment.
   Each new Web/Chat job downloads this run's Course and DeploymentMetadata.
   Reuse the existing Azure CLI service connection and environment bindings.
   Web uses Training. Chat uses approval-protected Training-Chat.
   Web reads Metadata/foundation.json and deploys Course/Website/Web.zip using
   az webapp deploy, with ShopChat__Enabled=false.
   Use the Web script I will provide next and fail if /health/live is not ready.
   Do not call DeployWeb before Chat or rebuild applications in deployment.
   Chat calls PublishImage, DeployChat, ConfigureWeb, Verify in that order.
   Add a failure-only authenticated step to disable chat and retain failed status.
   Keep B1 and managed identities. Do not add slots, secrets or broader permissions.
   Wait for my Web script and health-check requirements, then show proposed YAML.
   Do not edit files, execute commands, commit, push or approve.
   ```

   Copilot should wait for two more inputs: the Web deployment script and the
   health-check requirements. It may show a clarification card with answer
   fields and **Submit**, rather than a normal chat reply. This is expected.
   Stay in the same conversation and in **Ask** mode.

1. Provide the **Web deployment script** below. If Copilot shows a clarification
   card, paste the script into the field asking for it. Use the card's arrows
   to move between questions; the health-check answer is in the next step.
   Do not submit the card until both answers are filled in.

   If there is no clarification card, send one follow-up message containing
   **both** this instruction and the entire script below. Do not send the
   instruction alone:

   ```text
   Use this as the Web deployment portion of the generated AzureCLI@2 task's
   inlineScript. Keep authentication and target-variable bindings from the
   supplied CD task. Wait for my health-check requirements before proposing YAML.
   ```

   This is PowerShell inside the generated YAML task, not a complete pipeline.
   Do not run it in your local terminal.

   ```powershell
   $ErrorActionPreference = 'Stop'
   $PSNativeCommandUseErrorActionPreference = $true
   $course = "$(Pipeline.Workspace)/Course"
   $metadata = "$(Pipeline.Workspace)/Metadata"
   $foundation = Get-Content "$metadata/foundation.json" -Raw | ConvertFrom-Json
   $manifest = Get-Content "$course/manifest.json" -Raw | ConvertFrom-Json
   $zip = "$course/Website/Web.zip"
   if ($manifest.sourceVersion -ne "$(Build.SourceVersion)") { throw 'Wrong source revision.' }
   if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant() -ne $manifest.webZipSha256) {
     throw 'Web package mismatch.'
   }
   az webapp config appsettings set --resource-group $env:AZURE_RESOURCE_GROUP --name $foundation.webAppName.value --settings ShopChat__Enabled=false -o none
   az webapp deploy --resource-group $env:AZURE_RESOURCE_GROUP --name $foundation.webAppName.value --src-path $zip --type zip --clean true --restart true
   Write-Host "Web URL: $($foundation.webAppUrl.value)"
   ```

1. Provide the **health-check requirements** using the following text. If
   Copilot shows a **Health-check requirements** field, paste it there, then
   select **Submit** after checking that the Web script answer is also filled
   in. Otherwise, send it as the next message in the same chat:

   ```text
   Add Web liveness polling after the supplied Web deployment script.
   Require HTTP 200 from webAppUrl.value + /health/live, without authentication.
   Allow up to 12 attempts, 30-second request timeouts and 10-second waits.
   Retry only startup HTTP 404/502/503 or logged timeouts.
   Fail on other errors or exhaustion.
   You now have both the Web script and health-check requirements.
   Show the complete proposed YAML changes without editing files or running commands.
   ```

   Wait for Copilot to finish its response. If it asks another clarification
   question, answer it using the requirements above. A waiting-for-input card
   is not the YAML proposal. If Copilot only acknowledges the inputs, send
   **Show the complete proposed YAML changes now.**
1. Review the proposed YAML in the chat response. Once it matches the
   requirements, switch the **same conversation** to **Agent** mode and send:

   ```text
   Apply the reviewed Web and Chat stages, including the supplied Web script
   and health checks. Edit only .ado/eshoponweb-release-lab.yml.
   Do not run commands, change Azure resources, commit, push or approve.
   ```

   If Copilot requests approval, review the action before approving.
   Decline command execution or edits to other files. File edits may be
   applied without an approval prompt, depending on your settings.
1. Open **Source Control** and select `.ado/eshoponweb-release-lab.yml` under
   **Changes** to view the diff. Confirm it is the only changed file.
   Review the following locations in the generated YAML. Job names and task
   display names may differ; check their settings and behavior, not their labels.

   | Location in the YAML | What to check |
   |---|---|
   | `stage: CI` and `stage: Infrastructure` | CI is unchanged and Infrastructure's existing steps are preserved. |
   | `stage: Web` | `dependsOn: Infrastructure`; its deployment job uses `environment: Training`. |
   | `stage: Chat` | `dependsOn: Web`; its deployment job uses `environment: Training-Chat`, where you configured the approval. No approval script is needed in YAML. |
   | `condition` on Infrastructure, Web and Chat | Each requires successful predecessors, `deploy=true`, `refs/heads/main`, and a build reason other than `PullRequest`. |
   | Artifact downloads in both Web and Chat | Each job downloads this run's `Course` to `$(Pipeline.Workspace)/Course` and `DeploymentMetadata` to `$(Pipeline.Workspace)/Metadata`. |
   | Web's `AzureCLI@2` task | Uses the existing service connection and contains the supplied Web deployment script followed by liveness polling. It disables chat before deploying the ZIP and requires HTTP 200 from `/health/live` using the retry limits above. |
   | Chat's first `AzureCLI@2` task | Uses the existing service connection and runs the four deployment phases shown below, in order. |
   | Chat's second `AzureCLI@2` task | Has `condition: failed()`, authenticates through the same service connection, reads `Metadata/foundation.json`, and sets `ShopChat__Enabled=false` on the Web app. It must not hide the deployment failure. |

   **Locate, do not insert:** Under `stage: Chat`, find the first
   `AzureCLI@2` task, typically named **Publish tested image, deploy chat,
   configure Web and verify**. Expand its `inputs` section and compare it
   with this reference excerpt:

   ```yaml
   inputs:
     azureSubscription: '$(azureServiceConnection)'
     scriptType: pscore
     scriptLocation: inlineScript
     inlineScript: |
       $ErrorActionPreference = 'Stop'
       $PSNativeCommandUseErrorActionPreference = $true
       foreach ($phase in 'PublishImage', 'DeployChat', 'ConfigureWeb', 'Verify') {
         & "$(Pipeline.Workspace)/Course/Scripts/Deploy-Course.ps1" -Phase $phase -ArtifactRoot "$(Pipeline.Workspace)/Course" -MetadataRoot "$(Pipeline.Workspace)/Metadata"
       }
   ```

   `inlineScript: |` means the indented PowerShell runs inside this pipeline
   task. If the generated task already contains this sequence, leave it as is.
   Do not paste it into your terminal, add a duplicate task, or replace the
   whole Chat stage with this excerpt. Keep the task's existing `env` bindings,
   artifact downloads and the separate **Disable chat after failure** task.
   Both Chat tasks have an `inlineScript`, but they serve different purposes:
   the first deploys and verifies Chat; the second disables it only on failure.

   If a check fails, stay in the same **Agent** conversation and send a focused
   correction, replacing the bracketed text with the mismatch you found:

   ```text
   In .ado/eshoponweb-release-lab.yml, correct only this review finding:
   [Describe the mismatch and required behavior from the checklist.]
   Preserve the other reviewed stages, artifact downloads, service connection,
   environment-variable bindings, Web health checks and failure-only Chat containment.
   Do not run commands, change Azure resources, commit, push or approve.
   ```

   Review the resulting diff again. If all checks pass, continue to the commit
   step; no further prompt or manual script replacement is needed.
1. In the **VS Code terminal**, commit and push:

   ```powershell
   git add -- .ado\eshoponweb-release-lab.yml
   git --no-pager diff --cached
   git commit -m "Split Web and Chat deployment"
   git push --set-upstream origin feature/web-then-chat
   ```

1. In **Azure DevOps > Repos > Pull requests > New pull request**, select
   `feature/web-then-chat` as source and `main` as target.
   Review and complete it after applicable checks pass.

**Expected result:** The pipeline has separate Web and approved Chat stages.

## Task 5: Deploy Web, then approve Chat

1. In **Azure DevOps > Pipelines > eshoponweb-release-lab > Run pipeline**, select
   `main`, check **deploy**, and leave **useExistingFoundry unchecked**.
1. Check CI, Infrastructure and Web succeed. Open the Web task log and copy
   the printed Web URL.
1. Open that URL in your **browser**. Validate that the eShopOnWeb retail site
   is live and you can browse the product catalog.
1. Navigate back to **Azure DevOps** and use your Azure DevOps account to
   approve the waiting **Training-Chat** deployment.
1. Check the Chat stage completes successfully, including **Verify**.
1. Refresh the **Web page**. The **Ask the catalog assistant** link should now
   appear in the header. Select it to open Chat and enter:

   ```text
   Recommend a catalog mug costing less than 10 and give its price.
   ```

1. Check the response completes and its product card/price matches the catalog.
1. If a stage fails, copy the relevant error to **VS Code > Copilot Chat >
   Ask**, request a focused diagnosis, inspect the fix and rerun. Do not
   bypass tests, authentication or approval.
   If the fix changes application code or a deployment script, commit and
   merge it, then start a **new pipeline run** so CI publishes an updated
   **Course** artifact. Retrying a job in the old run still uses the old artifact.

**Expected result:** Web and catalog chat are deployed and usable.

## Exercise Summary

In this lab, you:

- Used precreated CI to build Web, Chat and the Docker image without completing another lab.
- Configured Microsoft Entra OIDC authentication, a separate Chat API registration and a Chat environment approval.
- Used GitHub Copilot to create separate Web and Chat deployment stages.
- Deployed Web to Azure App Service, then approved Chat deployment to Azure Container Apps.
- Tested the storefront and Foundry-powered catalog chat.

## Clean up

1. In **Azure DevOps**, disable the lab pipeline.
1. In **Azure Portal > Resource groups**, open the dedicated lab group.
   Confirm its name, then select **Delete resource group**.
1. Wait until that group is removed. Do not delete shared identities,
   registrations or resource groups.
1. Remove **eshop-release-azure** and the two Microsoft
   Entra app registrations only if they were created exclusively for this lab.
   Keep any shared registration.
1. Delete only the dedicated Azure DevOps project and local clone if no longer needed.