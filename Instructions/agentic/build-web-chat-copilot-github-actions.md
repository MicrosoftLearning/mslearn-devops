---
lab:
  topic: Agentic
  title: "Build Web and Chat with Copilot-assisted GitHub Actions"
  description: Create a multi-job Web and Chat build workflow with Copilot and troubleshoot a packaging failure.
  level: 400
  duration: 60 minutes
  islab: true
  primarytopics:
    - GitHub
    - GitHub Actions
    - GitHub Copilot
    - Agentic DevOps
---

# Build Web and Chat with Copilot-assisted GitHub Actions

## Exercise scenario

EShopOnWebDN11 is a sample retail application with a .NET 11 Web storefront for browsing a product catalog. Its separate ChatApi service uses a model deployed in Microsoft Foundry to answer customer questions and recommend products from that catalog.

Create a multi-job CI workflow for EShopOnWebDN11 Web and ChatApi. Use Copilot to add a dependent packaging job and correct a workflow error. The workflow does not deploy to Azure.

## Before you start

You need:

- GitHub access to create a repository, run Actions and open pull requests.
- Available Ubuntu hosted-runner capacity.
- Git, VS Code, PowerShell and Copilot Chat/Agent access.
- The [EShopOnWebDN11 sample repository](https://github.com/MicrosoftLearning/EShopOnWebDN11).

Use VS Code for edits, Copilot and Git commands. Use GitHub in your browser for repository settings, workflow runs and pull requests.

## Part 1: Establish the traditional build flow

## Task 1: Clone the source and create your repository

The lab guide stays in **mslearn-devops**. Clone the separate application repository for all source edits and workflow runs in this lab.

1. In **VS Code**, open an integrated PowerShell terminal in an unused parent directory. Run:

   ```powershell
   git clone --branch main --single-branch https://github.com/MicrosoftLearning/EShopOnWebDN11.git eshop-build-github-lab
   Set-Location eshop-build-github-lab
   git remote rename origin upstream
   code .
   ```

1. In **GitHub in your browser**, create an empty repository named **eshop-build-github-lab**. Leave initialization options under **Configuration** according the default settings:
- Visibility: Public
- Template: No template
- Add README: Off
- Add .gitignore: No .gitignore
- Add license: No license
- Hash algorithm: SHA-1

1. Once the empty repo got created in GitHub, switch back to **VS Code PowerShell terminal**, replace `YOUR-OWNER` and run:

   ```powershell
   git remote add origin https://github.com/YOUR-OWNER/eshop-build-github-lab.git
   git remote -v
   git push --set-upstream origin main
   git status --short
   ```

   This pushes your local repository to GitHub. Refresh your GitHub browser repository's **Code** page to see the directory structure, including `eShopOnWeb.sln`, `src` and `global.json` at the repository root.

1. Confirm `origin` points to your repository and `main` is its default branch.

**Expected result:** Your repository is open in VS Code and available in GitHub.

## Task 2: Create and run CI for Web and Chat

This YAML defines a manually run GitHub Actions CI workflow on a hosted Ubuntu runner. It installs the required SDK and tools, restores dependencies, builds Web and ChatApi, runs tests, and uploads **BuildOutput**. A separate packaging job is added in the next task.

1. In **VS Code Explorer**, at the cloned repository root, navigate to `.github` and its `workflows` subfolder. Inside `workflows`, create `eshop-build-lab.yml`. Paste and save:

   ```yaml
   name: Web and Chat build lab
   on:
     workflow_dispatch:
   permissions:
     contents: read
   jobs:
     ci:
       runs-on: ubuntu-latest
       steps:
         - uses: actions/checkout@v5
           with:
             persist-credentials: false
         - uses: actions/setup-dotnet@v5
           with:
             global-json-file: global.json
         - uses: actions/setup-node@v6
           with:
             node-version: '22'
         - name: Restore, build and test Web and Chat
           shell: pwsh
           working-directory: .
           env:
             VSTestTestCaseFilter: 'FullyQualifiedName!~Microsoft.eShopWeb.FunctionalTests.Web.Chat.CatalogChatTests.TracesCompletedAndFailedAnswersEvenWhenHttpReturns200'
           run: |
             $ErrorActionPreference = 'Stop'
             $PSNativeCommandUseErrorActionPreference = $true
             dotnet restore eShopOnWeb.sln -p:Configuration=Release -p:NuGetAudit=true -p:NuGetAuditMode=all -warnaserror
             dotnet build eShopOnWeb.sln -c Release --no-restore -warnaserror
             dotnet test eShopOnWeb.sln -c Release --no-build
             node --test tests/JavaScript/catalog-chat.test.cjs
         - name: Publish Web and Chat
           shell: pwsh
           working-directory: .
           env:
             BUILD_OUTPUT: ${{ runner.temp }}/BuildOutput
           run: |
             $ErrorActionPreference = 'Stop'
             $PSNativeCommandUseErrorActionPreference = $true
             dotnet publish src/Web/Web.csproj -c Release --no-build --no-restore -p:UseAppHost=false -o "$env:BUILD_OUTPUT/WebPublish"
             dotnet publish src/ChatApi/ChatApi.csproj -c Release --no-build --no-restore -p:UseAppHost=false -o "$env:BUILD_OUTPUT/ChatApi"
         - uses: actions/upload-artifact@v6
           with:
             name: BuildOutput
             path: ${{ runner.temp }}/BuildOutput
             if-no-files-found: error
             retention-days: 7
   ```

   The step-level `env` mapping applies a lab-only filter that excludes the two cases of one telemetry test affected by a stream-completion/cancellation race. All other .NET tests, JavaScript tests and restore-time vulnerability auditing remain enabled. Do not remove the test command or modify application tests. Preserve this filter when Copilot edits the workflow later; keep it at the same indentation level as `shell` and `run`, not inside the PowerShell script.

1. In the **VS Code terminal**, run:

   ```powershell
   git add -- .github\workflows\eshop-build-lab.yml
   git --no-pager diff --cached
   git commit -m "Add Web and Chat CI"
   git push origin main
   ```

1. Navigate to **GitHub > Actions** and select **Web and Chat build lab** in the workflow list. Select **Run workflow**, choose `main` and run.
1. Open the `ci` job. Check that build, tests and publish succeed.
1. Return to the run summary. Confirm **BuildOutput** is published.

**Expected result:** Web and Chat build, test and publish successfully.

## Part 2: Improve CI with bounded Copilot assistance

## Task 3: Add a packaging job with Copilot

1. Back in **VS Code's terminal**, create a Git branch:

   ```powershell
   git switch main
   git pull --ff-only origin main
   git switch -c feature/copilot-package-ci
   git branch --show-current
   ```

   Check the output is `feature/copilot-package-ci`. Do not create a folder with that name.
1. Open **Copilot Chat > Ask**. Attach the workflow. Enter:

   ```text
   Add a package job that needs ci. Use actions/download-artifact@v7 to download
   the current run's BuildOutput artifact to ${{ runner.temp }}/BuildOutput.
   Verify the published Web.dll and
   ChatApi.dll exist and create $env:RUNNER_TEMP/DeploymentPackages.
   Add PowerShell steps named Create Web ZIP and Create Chat ZIP. Set their
   working-directory to ${{ runner.temp }}/BuildOutput/WebPublish and
   ${{ runner.temp }}/BuildOutput/ChatApi respectively. Use
   [IO.Compression.ZipFile]::CreateFromDirectory to create Web.zip and
   ChatApi.zip in the output folder, with published files at the ZIP root.
   Use actions/upload-artifact@v6 to upload both ZIPs as the DeploymentPackages artifact. Fail if either
   published DLL is missing.
   Preserve tests, the step-level VSTestTestCaseFilter, publish steps and contents: read.
   Change only .github/workflows/eshop-build-lab.yml.
   Do not deploy, run commands, commit or push Git changes.
   Show the proposed steps first.
   ```

1. Review the proposal. Switch **Copilot Chat** to **Agent** mode and send:

   ```text
   Apply the proposed packaging job.
   Edit only .github/workflows/eshop-build-lab.yml.
   Do not run commands, commit, push or modify other files.
   ```

   If Copilot requests approval, review the action before approving. Decline command execution or edits to other files. File edits may be applied without an approval prompt, depending on your settings.
1. In **Source Control**, confirm only the workflow changed. The new job must depend on `ci`, use `actions/download-artifact@v7` to download the current run's artifact, use separate Web and Chat ZIP steps with the specified working directories, and publish both ZIPs with `actions/upload-artifact@v6`. Check that existing test commands and the step-level `VSTestTestCaseFilter` remain unchanged.

   **Only if needed:** If Copilot's job is missing or doesn't meet the requirements, or you don't have Copilot Chat available, replace the proposed packaging job with this one under `jobs`, at the same indentation as `ci`.

   ```yaml
     package:
       needs: ci
       runs-on: ubuntu-latest
       steps:
         - uses: actions/download-artifact@v7
           with:
             name: BuildOutput
             path: ${{ runner.temp }}/BuildOutput
         - name: Verify published DLLs
           shell: pwsh
           run: |
             $ErrorActionPreference = 'Stop'
             foreach ($dll in @(
                 "$env:RUNNER_TEMP/BuildOutput/WebPublish/Web.dll",
                 "$env:RUNNER_TEMP/BuildOutput/ChatApi/ChatApi.dll"
             )) {
                 if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "Published DLL missing: $dll" }
             }
             New-Item -ItemType Directory -Force -Path "$env:RUNNER_TEMP/DeploymentPackages" | Out-Null
         - name: Create Web ZIP
           shell: pwsh
           working-directory: ${{ runner.temp }}/BuildOutput/WebPublish
           run: |
             [IO.Compression.ZipFile]::CreateFromDirectory((Get-Location).Path, "$env:RUNNER_TEMP/DeploymentPackages/Web.zip")
         - name: Create Chat ZIP
           shell: pwsh
           working-directory: ${{ runner.temp }}/BuildOutput/ChatApi
           run: |
             [IO.Compression.ZipFile]::CreateFromDirectory((Get-Location).Path, "$env:RUNNER_TEMP/DeploymentPackages/ChatApi.zip")
         - uses: actions/upload-artifact@v6
           with:
             name: DeploymentPackages
             path: ${{ runner.temp }}/DeploymentPackages
             if-no-files-found: error
             retention-days: 7
   ```
1. In the **VS Code terminal**, commit and push:

   ```powershell
   git add -- .github\workflows\eshop-build-lab.yml
   git --no-pager diff --cached
   git commit -m "Add Copilot-assisted packaging job"
   git push --set-upstream origin feature/copilot-package-ci
   ```

1. In **GitHub > Actions > Web and Chat build lab > Run workflow**, select `feature/copilot-package-ci` from the branch list and run. Open the run and wait for both `ci` and `package` jobs to succeed.
1. On the run's **Summary** page, find **Artifacts**. Confirm that **BuildOutput** and **DeploymentPackages** are listed.
1. Download **DeploymentPackages** and confirm `Web.zip` contains `Web.dll` at its root and `ChatApi.zip` contains `ChatApi.dll` at its root.
1. In **GitHub > Pull requests**, select **New pull request**. Choose `main` as the base and `feature/copilot-package-ci` as the compare branch. Create the PR and leave it open for the next task.

**Expected result:** The package job publishes two ZIPs from the current run's tested output.

## Task 4: Diagnose a packaging error

1. Back in **VS Code**, open `.github/workflows/eshop-build-lab.yml` on `feature/copilot-package-ci`. Find the **Create Chat ZIP** step (typical around line 78) and change its `working-directory` from:

   ```yaml
   working-directory: ${{ runner.temp }}/BuildOutput/ChatApi
   ```

   to:

   ```yaml
   working-directory: ${{ runner.temp }}/BuildOutput/ChatApi-Missing
   ```

   Leave the DLL check unchanged. Save the file, then **commit** and **sync** the change using the VS Code **Source Control** pane. In the open PR, refresh and confirm the new commit appears.
1. In **GitHub > Actions**, run the workflow on `feature/copilot-package-ci`. Confirm `ci` succeeds and `package` fails. Open the failed packaging step and copy its relevant error lines.
1. Back in **Copilot Chat > Ask**, attach the workflow and sanitized error. Enter:

   ```text
   Diagnose this packaging failure. Identify the failing input and the
   smallest correction. Do not remove packaging, suppress errors,
   change tests or run commands.
   ```

1. Check the diagnosis against the downloaded artifact path. Switch **Copilot Chat** to **Agent** and ask it to restore the Chat ZIP source in the workflow only, without running commands or changing other inputs.
1. Inspect, commit and push the fix. Optionally, run the feature-branch workflow again in **GitHub Actions** and confirm success.

**Expected result:** Copilot helped correct the failure without bypassing it.

## Task 5: Enable automatic CI and merge

1. In **VS Code > Copilot Chat > Ask**, ask Copilot to propose an update to only the workflow's `on` section: add a `push` trigger for `main`, filtered to application/test sources (`src/**`, `tests/**`), the solution, SDK and build configuration (`*.sln`, `global.json`, `**/*.props`, `**/*.targets`, `.editorconfig`) and this workflow file. Keep `workflow_dispatch` and all build steps.
1. In the chat response, select **Apply in editor** and confirm `.github/workflows/eshop-build-lab.yml` as the active editor.
1. In **Source Control**, check that the updated `on` section matches this example. If needed, replace only that section with:

   ```yaml
   on:
     workflow_dispatch:
     push:
       branches:
         - main
       paths:
         - 'src/**'
         - 'tests/**'
         - '*.sln'
         - 'global.json'
         - '**/*.props'
         - '**/*.targets'
         - '.editorconfig'
         - '.github/workflows/eshop-build-lab.yml'
   ```

1. Inspect the change in **Source Control**, then commit and sync the workflow update.
1. In **GitHub**, review the PR after applicable checks pass. Select **Merge pull request**, then **Confirm merge**.
1. (Optional) Navigate to **Actions**. Check that the merge starts an automatic run and that .NET tests, packaging and artifact upload succeed.

**Expected result:** Main-branch changes automatically build Web and Chat.

## Exercise Summary

In this lab, you:

- Created a GitHub Actions CI workflow to build, test and publish the .NET 11 Web and Chat applications.
- Packaged the tested Web and ChatApi files as separate ZIP artifacts in a dependent job.
- Used GitHub Copilot to generate workflow steps and troubleshoot a packaging error.
- Merged the workflow changes and verified automatic CI on `main`.

## Clean up

1. In **GitHub**, disable the workflow if keeping the repository.
1. Delete only the dedicated lab repository and local clone if no longer needed.
1. Do not delete Azure resources; this lab created none.