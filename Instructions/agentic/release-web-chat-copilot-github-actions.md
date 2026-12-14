---
lab:
  topic: Agentic
  title: "Deploy Web then Chat with Copilot-assisted GitHub Actions"
  description: Use precreated CI and Copilot to configure multijob Web and Chat deployment.
  level: 400
  duration: 45 minutes
  islab: true
  primarytopics:
    - GitHub
    - GitHub Actions
    - Azure
    - GitHub Copilot
    - Agentic DevOps
---

# Deploy Web then Chat with Copilot-assisted GitHub Actions

## Exercise scenario

EShopOnWebDN11 is a sample retail application with a .NET 11 Web storefront
for browsing a product catalog. Its separate, containerized ChatApi service
uses a model deployed in Microsoft Foundry to answer customer questions and
recommend products from that catalog.

Use supplied CI to deploy EShopOnWebDN11 infrastructure, deploy Web to Azure
App Service, then approve and deploy Chat to Azure Container Apps.
No previous lab is required.

## Before you start

You need:

- GitHub access to create a repository, run Actions and administer environments
  with required reviewers. Use a public repository for GitHub Free, Pro or
  Team; private repositories need a plan that supports required reviewers.
- Git, VS Code, Azure CLI, PowerShell 7.4 or later and Copilot Chat/Agent access.
- Available Ubuntu hosted-runner capacity.
- An Azure subscription with a dedicated empty resource group, or permission
  to create one. You create or select this group in Task 3.
- B1 App Service, Container Apps and Foundry model quota in the chosen regions.
- Your account must have **Contributor** and **Role Based Access Control
  Administrator**, or **Owner**, on the lab resource group, plus Microsoft
  Entra permissions to create app registrations and service principals.
  Subscription-wide Owner access is not required for the manual setup.
- Permission to configure and approve the Chat environment using your GitHub
  account, or an available authorized reviewer if self-review is prohibited.

This lab uses **OIDC workload identity federation with Microsoft Entra ID**.
GitHub Actions authenticates as a dedicated service principal without a client
secret. OIDC is the authentication method; the service principal is the identity.

In Task 3, you create and record:

- **Deployment Application (client) ID**: used by `azure/login`.
- **Deployment service principal Object ID**: from **Enterprise applications**,
  used for Azure role assignments.
- **Chat API Application (client) ID**: from a separate registration, used
  to identify the Chat API when Web requests access tokens.
- **Directory (tenant) ID** and **Subscription ID**: identify the Azure target.

These IDs are configuration values, not secrets. Do not create or store client
secrets in YAML or Copilot prompts. Use only dedicated lab resources.

## Part 1: Prepare the supplied workflow

## Task 1: Clone the source and create your repository

The lab guide stays in **mslearn-devops**. Clone the separate application
repository for all source edits and workflow runs in this lab.

1. In **VS Code**, open an integrated PowerShell terminal in an unused parent
   directory. Run:

   ```powershell
   git clone --branch main --single-branch https://github.com/MicrosoftLearning/EShopOnWebDN11.git eshop-release-github-lab
   Set-Location eshop-release-github-lab
   git remote rename origin upstream
   code .
   ```

1. In **GitHub in your browser**, create an empty repository named
   **eshop-release-github-lab**. Choose **Public** unless your plan supports
   required reviewers for private repositories. Leave initialization options
   unselected. Publish only the supplied sample and non-secret lab changes.
1. In the **VS Code terminal**, replace `YOUR-OWNER` and run:

   ```powershell
   git remote add origin https://github.com/YOUR-OWNER/eshop-release-github-lab.git
   git remote -v
   git push --set-upstream origin main
   ```

1. Check `origin` is your repository and `eShopOnWeb.sln`, `src`, `infra` and
   `.github` are at the repository root.

**Expected result:** Your lab repository is open in VS Code.

## Task 2: Register the precreated CI workflow

The supplied workflow contains `ci`, `infrastructure` and `cd` jobs. CI builds,
tests and packages Web and Chat, including the Docker image, as **Course**.
The manual-run `deploy` input controls Azure deployment and is off by default.
In this task, run CI only; you will split `cd` into `web` and `chat` later.

1. In the **VS Code terminal**, run:

   ```powershell
   New-Item -ItemType Directory -Path .github\workflows -Force | Out-Null
   Copy-Item .github\workflows\eshoponweb-chat-cicd.yml .github\workflows\eshoponweb-release-lab.yml
   (Get-Content .github\workflows\eshoponweb-release-lab.yml -Raw).Replace(
       'name: eShop .NET 11 Web and Foundry Chat',
       'name: eShop .NET 11 Web and Foundry Chat - release lab'
   ) | Set-Content .github\workflows\eshoponweb-release-lab.yml
   ```

1. In **VS Code**, open `.github/workflows/eshoponweb-release-lab.yml`.
   In the `ci` job, find the step named **Test, audit, validate Bicep and
   package both apps and tested image**. Add the `env` mapping below if it
   is absent. Keep `env` at the same indentation level as `shell` and `run`,
   not inside the PowerShell script:

   ```yaml
      - name: Test, audit, validate Bicep and package both apps and tested image
        shell: pwsh
        env:
          VSTestTestCaseFilter: 'FullyQualifiedName!~Microsoft.eShopWeb.FunctionalTests.Web.Chat.CatalogChatTests.TracesCompletedAndFailedAnswersEvenWhenHttpReturns200'
        run: |
          & ./scripts/Build-Course.ps1 -ArtifactRoot "$env:RUNNER_TEMP/Course" -SourceVersion "${{ github.sha }}" -BuildChatImage
   ```

   This lab-only filter excludes the two cases of one telemetry test affected
   by a stream-completion/cancellation race. All other tests, vulnerability
   auditing, Bicep validation and artifact/container packaging remain enabled.
   Do not remove the build step or modify the shared build script. When Copilot
   modifies deployment jobs later, preserve this configured CI step.
1. In the **VS Code terminal**, commit and push the workflow:

   ```powershell
   git add -- .github\workflows\eshoponweb-release-lab.yml
   git --no-pager diff --cached
   git commit -m "Add supplied release workflow"
   git push origin main
   ```

1. In **GitHub > Actions**, select **eShop .NET 11 Web and Foundry Chat - release lab**
   and **Run workflow**.
   Select `main` and leave **deploy unchecked**.
1. Check CI succeeds, **Course** is published and deployment jobs are skipped.

**Expected result:** Supplied CI builds Web, Chat and the Docker image.

## Task 3: Configure variables, OIDC and approval

### Prepare the lab resource group and check your access

1. In **Azure Portal > Resource groups**, choose the dedicated resource group
   provided by your lab. If none is provided, select **Create**, choose your
   subscription, enter a name such as `rg-eshop-release-lab01`, select a region
   with the required quota, and complete **Review + create > Create**.
1. Open the group. Confirm it is dedicated to this lab and contains no
   application resources. Record its **Resource group name** and
   **Subscription ID**. In **Subscriptions > your subscription > Properties**,
   also record the **Directory (tenant) ID**.
1. In the resource group's **Access control (IAM) > Check access > View my
   access**, check your active role assignments, including inherited ones:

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

Create both the app registration and its service principal before configuring
OIDC. The service principal is the entry shown under Microsoft Entra
**Enterprise applications**.

1. In a **VS Code PowerShell terminal**, replace the placeholders with the
   tenant and subscription IDs recorded above, and a unique deployment
   identity name such as `eshoponweb-github-deploy-lab01`. Then run:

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
1. Record the printed **ClientId** for `AZURE_CLIENT_ID` and
   **ServicePrincipalObjectId** for `DEPLOYMENT_PRINCIPAL_ID`.
   These are different IDs. Do not use the app registration's object ID.
1. In **Azure Portal > Resource groups > your lab group > Access control (IAM)**,
   select **Add > Add role assignment** and choose **Contributor**.
   Under **Members**, select **User, group, or service principal**, select
   the service principal using your unique deployment identity name, and
   complete **Review + assign**.
1. Repeat for **Role Based Access Control Administrator**, using the same
   identity and resource group. Under **Conditions**, choose **Allow user to
   assign all roles (highly privileged)** for this dedicated lab.
   This role lets infrastructure deployment assign access to application identities.
1. Open **Role assignments** and confirm the deployment identity has both roles
   at **This resource** scope. Do not grant it subscription-wide roles or Owner.

**Expected result:** The deployment identity exists and has both required roles
on the lab resource group.

### Configure GitHub environments and OIDC trust

1. In **GitHub > Settings > Environments**, create **Training** and
   **Training-Chat**. In each environment's **Deployment branches and tags**,
   select **Selected branches and tags** and add a branch rule for `main`.
1. Open **Training-Chat**. Under **Deployment protection rules**, add the
   authorized **Required reviewers** and select **Save protection rules**.
   For a solo lab, add your own GitHub account and leave **Prevent self-review**
   unchecked. If your organization requires a different reviewer, arrange
   their approval before continuing. Leave **Training** without required
   reviewers so infrastructure and Web can deploy before Chat approval.
   If **Required reviewers** is unavailable, stop and use a repository/plan
   that supports it; do not replace the approval with a script or bypass it.
1. In **Azure Portal > Microsoft Entra ID > App registrations > All applications**,
   open the deployment registration matching the recorded **ClientId**.
   Do not open the separate Chat API registration. Under **Certificates & secrets >
   Federated credentials**, select **Add credential**, then **GitHub Actions
   deploying Azure resources**.
1. Enter your GitHub owner and repository **eshop-release-github-lab**.
   Select **Environment** as the entity type and enter **Training** as the
   environment. Name the credential **github-training**.
   Keep the generated issuer `https://token.actions.githubusercontent.com`
   and audience `api://AzureADTokenExchange`, then select **Add**.
1. Add a second credential for the same owner and repository, using
   **Training-Chat** as the environment and **github-training-chat** as the name.
1. Check that both credentials reference your exact owner/repository and
   their matching environment names. The subjects must be
   `repo:YOUR-OWNER/eshop-release-github-lab:environment:Training` and
   `repo:YOUR-OWNER/eshop-release-github-lab:environment:Training-Chat`.
   Replace `YOUR-OWNER` with your actual owner. Do not create branch, pull-request or
   wildcard trust in place of these environment credentials.

### Register the Chat API in Microsoft Entra ID

1. Return to the same **VS Code PowerShell terminal** at the cloned repository
   root. Reuse the variables and Azure sign-in from the deployment identity
   setup. Replace the placeholder with a unique Chat API registration name
   using letters, numbers and hyphens, such as `eshop-chat-api-lab01`, then run:

   ```powershell
   $registrationName = "YOUR-CHAT-API-REGISTRATION-NAME"
   .\scripts\New-ChatApiRegistration.ps1 -DisplayName $registrationName -TenantId $tenantId
   ```

   The helper creates a separate single-tenant API registration with v2 access
   tokens and its service principal, without a client secret. Run it once,
   not on every workflow execution.
1. In **Azure Portal > Microsoft Entra ID > App registrations > All applications**,
   open the registration using the name you entered. Check its **Application
   (client) ID** matches the helper's printed **CHAT_API_CLIENT_ID**.
   Use this value for `CHAT_API_CLIENT_ID`, not the deployment identity's client ID.
   If setup fails after creation, finish configuring the reported registration
   rather than rerunning the helper and creating another.

### Configure workflow variables and review OIDC login

1. Back in **GitHub > Settings > Secrets and variables > Actions > Variables**,
   add repository variables:

   | Variable | Value to enter |
   |---|---|
   | `AZURE_CLIENT_ID` | Deployment registration's Application (client) ID |
   | `AZURE_TENANT_ID` | Subscription tenant ID |
   | `AZURE_SUBSCRIPTION_ID` | Lab subscription ID |
   | `DEPLOYMENT_PRINCIPAL_ID` | Deployment Enterprise application's Object ID |
   | `AZURE_RESOURCE_GROUP` | Dedicated lab resource-group name |
   | `AZURE_LOCATION` | Hosting region with B1 and Container Apps quota |
   | `FOUNDRY_LOCATION` | Region with model quota |
   | `FOUNDRY_DEPLOYMENT_NAME` | Approved model deployment name, such as `gpt-5.4-mini` |
   | `CHAT_API_CLIENT_ID` | Separate Chat API registration's Application (client) ID |

1. In **VS Code**, open `.github/workflows/eshoponweb-release-lab.yml`, the copy
   created in Task 2. Check its `infrastructure` and `cd` jobs use
   the supplied `azure/login@v3` and job-level `id-token: write`, as in this
   example. Preserve the version in the supplied workflow:

   ```yaml
   permissions:
     contents: read
     id-token: write
   steps:
     - uses: azure/login@v3
       with:
         client-id: ${{ vars.AZURE_CLIENT_ID }}
         tenant-id: ${{ vars.AZURE_TENANT_ID }}
         subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
   ```

   This is the authentication portion of each deployment job, not a complete
   workflow. Keep the existing artifact downloads and deployment steps.
   CI must not receive `id-token: write`. The Web and Chat jobs you create
   next must retain this OIDC login pattern. This is a configuration review;
   the CI-only run does not authenticate to Azure. The deployment run in
   Task 5 verifies OIDC sign-in.

**Expected result:** Your deployment identity, two environment-specific OIDC
credentials, separate Chat API registration, variables and Chat approval are configured.

## Part 2: Deploy Web and Chat

## Task 4: Create Web and Chat jobs with Copilot

You will ask Copilot to propose YAML, review it, then use Agent mode to apply
it. The final Source Control check verifies those edits; it is not another
code-generation or script-insertion step.

1. Back in **VS Code's terminal**, create a Git branch:

   ```powershell
   git switch -c feature/web-then-chat
   git branch --show-current
   ```

   Check the output is `feature/web-then-chat`.
1. Open **Copilot Chat** and select **Ask** mode. Attach the lab workflow,
   `scripts/Deploy-Course.ps1` and
   `infra/chat-foundation.bicep`. Send this first prompt:

   ```text
   Propose changes only to .github/workflows/eshoponweb-release-lab.yml.
   Keep supplied ci unchanged and preserve infrastructure's existing steps.
   Replace cd with web and chat jobs: ci -> infrastructure -> web -> chat.
   Require successful needs, deploy=true and main only; block PR deployment.
   Each new web/chat job downloads this run's Course and DeploymentMetadata.
   Reuse the supplied azure/login version with OIDC and target variables.
   Grant id-token: write only in deploy jobs; do not use a client secret.
   Web uses Training. Chat uses approval-protected Training-Chat.
   Web reads Metadata/foundation.json and deploys Course/Website/Web.zip using
   az webapp deploy, with ShopChat__Enabled=false.
   Use the Web script I will provide next and fail if /health/live is not ready.
   Do not call DeployWeb before Chat or rebuild applications in deployment.
   Chat calls PublishImage, DeployChat, ConfigureWeb, Verify in that order.
   Add a failure-only authenticated step to disable chat and retain failed status.
   Keep B1, managed identities and non-cancelling release concurrency.
   Do not add slots, secrets or broader permissions.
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
   Use this as the Web deployment portion of a step with shell: pwsh,
   inside its run block, after azure/login. Keep authentication and
   target-variable bindings from the supplied cd job.
   Wait for my health-check requirements before proposing YAML.
   ```

   This is PowerShell inside the generated workflow step, not a complete
   workflow. Do not run it in your local terminal.

   ```powershell
   $ErrorActionPreference = 'Stop'
   $PSNativeCommandUseErrorActionPreference = $true
   $course = "$PWD/Course"
   $metadata = "$PWD/Metadata"
   $foundation = Get-Content "$metadata/foundation.json" -Raw | ConvertFrom-Json
   $manifest = Get-Content "$course/manifest.json" -Raw | ConvertFrom-Json
   $zip = "$course/Website/Web.zip"
   if ($manifest.sourceVersion -ne "${{ github.sha }}") { throw 'Wrong source revision.' }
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
   Apply the reviewed web and chat jobs, including the supplied Web script
   and health checks. Edit only .github/workflows/eshoponweb-release-lab.yml.
   Do not run commands, change Azure resources, commit, push or approve.
   ```

   If Copilot requests approval, review the action before approving.
   Decline command execution or edits to other files. File edits may be
   applied without an approval prompt, depending on your settings.
1. Open **Source Control** and select `.github/workflows/eshoponweb-release-lab.yml`
   under **Changes** to view the diff. Confirm it is the only changed file.
   Review the following locations in the generated YAML. Job names and step
   display names may differ; check their settings and behavior, not their labels.

   | Location in the YAML | What to check |
   |---|---|
   | `jobs.ci` and `jobs.infrastructure` | CI, including the lab-only test filter, is unchanged and infrastructure's existing steps are preserved. |
   | `jobs.web` | `needs: infrastructure` and `environment: Training`. |
   | `jobs.chat` | `needs: web` and `environment: Training-Chat`, where you configured required reviewers. No approval script is needed in YAML. |
   | Job-level `if` on infrastructure, web and chat | Each requires successful predecessors, `inputs.deploy == true`, `github.ref == 'refs/heads/main'` and no pull-request deployment. Do not use `always()` to bypass predecessor failures. |
   | Permissions and login in each deployment job | Job-level `contents: read` and `id-token: write`, then the supplied `azure/login` version with the existing client, tenant and subscription variables. CI has no token-write permission. |
   | Artifact downloads in both web and chat | Each job downloads this run's `Course` to `Course` and `DeploymentMetadata` to `Metadata`, not artifacts from another run. |
   | Web's deployment step | Uses `shell: pwsh`, contains the supplied Web script followed by liveness polling, and retains `AZURE_RESOURCE_GROUP`. It disables chat before deploying the ZIP and requires HTTP 200 from `/health/live` using the retry limits above. |
   | Chat's deployment step | Uses `shell: pwsh`, retains the supplied deployment environment variables, and runs the four phases shown below in order. |
   | Chat's failure-only step | Has `if: ${{ failure() }}`, uses the job's authenticated Azure session, reads `Metadata/foundation.json`, and sets `ShopChat__Enabled=false` on the Web app. It must not hide the deployment failure with `continue-on-error` or a success-shaped fallback. |
   | Workflow-level `concurrency` | Preserves `group: eshop-chat-training` and `cancel-in-progress: false` to avoid overlapping deployments to the same lab resources. |

   **Locate, do not insert:** Under `jobs.chat.steps`, find the deployment
   step, typically named **Publish tested image, deploy chat, configure Web
   and verify**. Compare it with this reference excerpt:

   ```yaml
   - name: Publish tested image, deploy chat, configure Web and verify
     shell: pwsh
     run: |
       $ErrorActionPreference = 'Stop'
       $PSNativeCommandUseErrorActionPreference = $true
       foreach ($phase in 'PublishImage', 'DeployChat', 'ConfigureWeb', 'Verify') {
         & ./Course/Scripts/Deploy-Course.ps1 -Phase $phase -ArtifactRoot "$PWD/Course" -MetadataRoot "$PWD/Metadata"
       }
   ```

   `run: |` means the indented PowerShell runs inside this workflow step.
   If the generated step already contains this sequence, leave it as is.
   Do not paste it into your terminal, add a duplicate step, or replace the
   whole Chat job with this excerpt. Keep environment-variable bindings,
   artifact downloads, `azure/login` and the separate **Disable chat after
   failure** step. The first step deploys and verifies Chat; the second
   disables it only on failure. If Azure login itself fails, containment
   cannot authenticate either; resolve that error rather than suppressing it.

   If a check fails, stay in the same **Agent** conversation and send a focused
   correction, replacing the bracketed text with the mismatch you found:

   ```text
   In .github/workflows/eshoponweb-release-lab.yml, correct only this review finding:
   [Describe the mismatch and required behavior from the checklist.]
   Preserve the other reviewed jobs, artifact downloads, OIDC login,
   environment-variable bindings, Web health checks and failure-only Chat containment.
   Do not run commands, change Azure resources, commit, push or approve.
   ```

   Review the resulting diff again. If all checks pass, continue to the commit
   step; no further prompt or manual script replacement is needed.
1. In the **VS Code terminal**, commit and push:

   ```powershell
   git add -- .github\workflows\eshoponweb-release-lab.yml
   git --no-pager diff --cached
   git commit -m "Split Web and Chat deployment"
   git push --set-upstream origin feature/web-then-chat
   ```

1. In **GitHub > Pull requests > New pull request**, select `main` as base
   and `feature/web-then-chat` as compare.
   Review and merge it after applicable checks pass.

**Expected result:** The workflow has separate Web and approved Chat jobs.

## Task 5: Deploy Web, then approve Chat

1. In **GitHub > Actions > eShop .NET 11 Web and Foundry Chat - release lab > Run workflow**,
   select `main`.
   Check **deploy** and leave **useExistingFoundry unchecked**.
1. Check CI, infrastructure and web succeed. Open the Web step log and copy
   the printed Web URL.
1. Open that URL in your **browser**. Validate that the eShopOnWeb retail site
   is live and you can browse the product catalog, while chat is disabled.
1. Back in **GitHub Actions**, select **Review deployments**, select
   **Training-Chat** and approve it using your configured reviewer account.
   If a different reviewer is required, ask that person to approve it.
1. Check `chat` completes successfully, including **Verify**.
1. Refresh the **Web page**. The **Ask the catalog assistant** link should now
   appear in the header. Select it to open Chat and enter:

   ```text
   Recommend a catalog mug costing less than 10 and give its price.
   ```

1. Check the response completes and its product card/price matches the catalog.
1. If a job fails, copy the relevant error to **VS Code > Copilot Chat > Ask**,
   request a focused diagnosis, inspect the fix and rerun. Do not bypass
   tests, authentication or approval.
   If the fix changes application code or a deployment script, commit and
   merge it, then start a **new workflow run** so CI publishes an updated
   **Course** artifact. Re-running jobs in the old run uses the old commit;
   re-running only failed jobs also retains artifacts from its original CI.

**Expected result:** Web and catalog chat are deployed and usable.

## Exercise Summary

In this lab, you:

- Used precreated CI to build Web, Chat and the Docker image without completing another lab.
- Created a Microsoft Entra deployment identity, configured GitHub OIDC trust and registered the separate Chat API.
- Restricted deployment permissions to the lab resource group and configured a Chat environment approval.
- Used GitHub Copilot to create separate Web and Chat deployment jobs.
- Deployed Web to Azure App Service, then approved Chat deployment to Azure Container Apps.
- Tested the storefront and Foundry-powered catalog chat.

## Troubleshooting

| Problem | Action |
|---|---|
| OIDC sign-in fails for Chat | Check the exact Training-Chat federated credential and token permission. |
| Deployment cannot assign roles | Check the deployment identity's Contributor and Role Based Access Control Administrator assignments on the lab group. |
| B1 or model quota is unavailable | Stop and obtain an approved quota or region change. |
| Chat remains pending | Check the required reviewer in **Settings > Environments > Training-Chat**. |
| Required reviewers is unavailable | Use a public lab repository or a plan that supports required reviewers for private repositories. Do not bypass the approval. |

## Clean up

1. In **GitHub**, disable the release workflow.
1. In **Azure Portal > Resource groups**, open the dedicated lab group.
   Confirm its name, then select **Delete resource group**.
1. Wait until that group is removed. Do not delete shared identities,
   registrations or resource groups.
1. Remove the deployment app registration matching your recorded
   `AZURE_CLIENT_ID` and the separate Chat API registration only if they were
   created exclusively for this lab. Keep any shared registration.
1. Delete only the dedicated GitHub repository and local clone if no longer needed.

## Additional resources

- [GitHub deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- [Authenticate GitHub Actions to Azure with OIDC](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect)
- [Chat API registration helper](https://github.com/MicrosoftLearning/EShopOnWebDN11/blob/main/scripts/New-ChatApiRegistration.ps1)
- [Supplied release workflow](https://github.com/MicrosoftLearning/EShopOnWebDN11/blob/main/.github/workflows/eshoponweb-chat-cicd.yml)
