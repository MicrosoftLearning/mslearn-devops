---
lab:
  topic: Agentic
  title: "Build Web and Chat with Copilot-assisted Azure Pipelines"
  description: Create a multi-stage Web and Chat build pipeline with Copilot and troubleshoot a packaging failure.
  level: 400
  duration: 60 minutes
  islab: true
  primarytopics:
    - Azure DevOps
    - Azure Pipelines
    - GitHub Copilot
    - Agentic DevOps
---

# Build Web and Chat with Copilot-assisted Azure Pipelines

## Exercise scenario

EShopOnWebDN11 is a sample retail application with a .NET 11 Web storefront for browsing a product catalog. Its separate ChatApi service uses a model deployed in Microsoft Foundry to answer customer questions and recommend products from that catalog.

In this exercise, you create a multi-stage CI pipeline for Web and ChatApi. Use GitHub Copilot to add a packaging stage and diagnose a pipeline error. The pipeline does not deploy to Azure.

## Before you start

You need:

- Azure DevOps access to create a private project, pipeline and pull requests.
- Available Ubuntu hosted-agent capacity.
- Git, VS Code, PowerShell and Copilot Chat/Agent (paid subscription) access.
- The [EShopOnWebDN11 sample repository](https://github.com/MicrosoftLearning/EShopOnWebDN11).

Use VS Code for edits, Copilot and Git commands. Use Azure DevOps in your browser for repository settings, pipeline runs and pull requests.

## Exercise 1: Establish the traditional build flow

## Task 1: Clone the sample and create your Azure Repos repository

The lab guide stays in **mslearn-devops**. Clone the separate application repository for all source edits and pipeline runs in this lab.

1. In **VS Code**, open an integrated PowerShell terminal in an unused parent directory. Run:

   ```powershell
   git clone --branch main --single-branch https://github.com/MicrosoftLearning/EShopOnWebDN11.git eshop-build-ado-lab
   Set-Location eshop-build-ado-lab
   git remote rename origin upstream
   code .
   ```

1. In **Azure DevOps in your browser**, create a private Git project named **eshop-build-ado-lab**.
1. Leave the repository empty: do not initialize a README or import another repository. In **Repos > Files**, copy its HTTPS URL, which is listed under the **Clone to your computer** section.
1. In **VS Code > Terminal > PowerShell**, replace `YOUR-REPOSITORY-HTTPS-URL` with that Azure Repos URL and run:

   ```powershell
   git remote add origin YOUR-REPOSITORY-HTTPS-URL
   git remote -v
   git push --set-upstream origin main
   git status --short
   ```

   This pushes your local repository to Azure DevOps. Refresh **Repos > Files** to see the directory structure, including `eShopOnWeb.sln`, `src` and `global.json` at the repository root.

1. In **Azure DevOps > Repos > Branches**, confirm `main` is the default branch; set it as default if needed.

## Task 2: Create and run CI for Web and Chat

This YAML defines a manually run CI pipeline on an Azure DevOps hosted Ubuntu agent. It installs the required SDK and tools, restores dependencies, builds Web and ChatApi, runs tests, and publishes their output as **BuildOutput**. A separate packaging stage is added in the next task.

1. In **VS Code Explorer**, create `.ado/eshop-build-lab.yml` at the repository root, paste this baseline and save the file:

   ```yaml
   trigger: none
   pool:
     vmImage: ubuntu-latest
   variables:
     sampleRoot: '$(Build.SourcesDirectory)'
   stages:
   - stage: CI
     jobs:
     - job: BuildAndTest
       steps:
       - checkout: self
       - task: UseDotNet@2
         inputs:
           packageType: sdk
           useGlobalJson: true
           workingDirectory: '$(sampleRoot)'
       - task: UseNode@1
         inputs:
           version: '22.x'
       - pwsh: |
           $ErrorActionPreference = 'Stop'
           $PSNativeCommandUseErrorActionPreference = $true
           dotnet restore eShopOnWeb.sln -p:Configuration=Release -p:NuGetAudit=true -p:NuGetAuditMode=all -warnaserror
           dotnet build eShopOnWeb.sln -c Release --no-restore -warnaserror
           dotnet test eShopOnWeb.sln -c Release --no-build
           node --test tests/JavaScript/catalog-chat.test.cjs
         workingDirectory: '$(sampleRoot)'
         displayName: Restore, build and test Web and Chat
         env:
           VSTestTestCaseFilter: 'FullyQualifiedName!~Microsoft.eShopWeb.FunctionalTests.Web.Chat.CatalogChatTests.TracesCompletedAndFailedAnswersEvenWhenHttpReturns200'
       - pwsh: |
           $ErrorActionPreference = 'Stop'
           $PSNativeCommandUseErrorActionPreference = $true
           $output = "$(Build.ArtifactStagingDirectory)/BuildOutput"
           dotnet publish src/Web/Web.csproj -c Release --no-build --no-restore -p:UseAppHost=false -o "$output/WebPublish"
           dotnet publish src/ChatApi/ChatApi.csproj -c Release --no-build --no-restore -p:UseAppHost=false -o "$output/ChatApi"
         workingDirectory: '$(sampleRoot)'
         displayName: Publish Web and Chat
       - task: PublishPipelineArtifact@1
         inputs:
           targetPath: '$(Build.ArtifactStagingDirectory)/BuildOutput'
           artifact: BuildOutput
   ```

   The step-level `env` mapping applies a lab-only filter that excludes the two cases of one telemetry test affected by a stream-completion/cancellation race. All other .NET tests, JavaScript tests and restore-time vulnerability auditing remain enabled. Do not remove the test command or modify application tests. Preserve this filter when Copilot edits the pipeline later; keep it at the same indentation level as `displayName`, not inside the PowerShell script.

1. In the **VS Code terminal**, run:

   ```powershell
   git add -- .ado\eshop-build-lab.yml
   git --no-pager diff --cached
   git commit -m "Add Web and Chat build baseline"
   git push origin main
   ```

1. In **Azure DevOps in your browser**, select **Pipelines > Create pipeline > Azure DevOps > Select 'eshop-build-ado-lab' repo > Existing Azure Pipelines YAML file**. Choose `main` and `/.ado/eshop-build-lab.yml`.
1. Select **Continue**. Next, select **Review pipeline**. Then, select **Save and run**.
1. Wait for the pipeline to run. **Select** it to open the details.
1. Open the **CI > BuildAndTest** job. Check that build, tests and publish succeed.
1. Return to the run summary. Confirm **BuildOutput** is published.

## Exercise 2: Improve CI with bounded Copilot assistance

## Task 3: Add a packaging stage with Copilot

1. Back in **VS Code's terminal**, create a Git branch:

   ```powershell
   git switch main
   git pull --ff-only origin main
   git switch -c feature/copilot-package-ci
   git branch --show-current
   ```

   Check the output is `feature/copilot-package-ci`. Do not create a folder with that name.
1. Open **Copilot Chat > Ask**. Attach `.ado/eshop-build-lab.yml`. Enter:

   ```text
   Add a Package stage depending on CI. Download the current run's BuildOutput
   artifact to $(Pipeline.Workspace)/BuildOutput. Use two ArchiveFiles@2 tasks
   to create Web.zip from WebPublish and ChatApi.zip from ChatApi. Set
   includeRootFolder to false so published files are at the ZIP root.
   Publish both ZIPs as the DeploymentPackages artifact.
   Fail if either published DLL is missing. Preserve existing restore, tests and publish.
   Preserve the test step's VSTestTestCaseFilter environment mapping.
   Change only .ado/eshop-build-lab.yml. Do not deploy, run model calls,
   edit application files, execute commands, commit or push.
   Show the proposed steps first.
   ```

1. Review the proposal. Switch **Copilot Chat** to **Agent** mode and send:

   ```text
   Apply the proposed packaging stage.
   Edit only .ado/eshop-build-lab.yml.
   Do not run commands, commit, push or modify other files.
   ```

   If Copilot requests approval, review the requested action before approving. Decline command execution or edits to other files. Depending on your settings, file edits may be applied without an approval prompt.
1. In **Source Control**, confirm only `.ado/eshop-build-lab.yml` changed. The new stage must depend on CI, download the current run's artifact, use two `ArchiveFiles@2` tasks and publish both ZIPs, with existing test commands and the step-level `VSTestTestCaseFilter` unchanged.

   **Only if needed:** If Copilot's stage is missing or doesn't meet the requirements, or you don't have Copilot Chat available, replace the proposed packaging stage with this one at the same indentation as `- stage: CI`.

   ```yaml
   - stage: Package
     dependsOn: CI
     jobs:
     - job: PackageApps
       steps:
       - task: DownloadPipelineArtifact@2
         inputs:
           buildType: current
           artifactName: BuildOutput
           targetPath: '$(Pipeline.Workspace)/BuildOutput'
       - pwsh: |
           $ErrorActionPreference = 'Stop'
           foreach ($dll in @(
               '$(Pipeline.Workspace)/BuildOutput/WebPublish/Web.dll',
               '$(Pipeline.Workspace)/BuildOutput/ChatApi/ChatApi.dll'
           )) {
               if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "Published DLL missing: $dll" }
           }
           New-Item -ItemType Directory -Force -Path '$(Build.ArtifactStagingDirectory)/DeploymentPackages' | Out-Null
         displayName: Verify published DLLs
       - task: ArchiveFiles@2
         inputs:
           rootFolderOrFile: '$(Pipeline.Workspace)/BuildOutput/WebPublish'
           includeRootFolder: false
           archiveType: zip
           archiveFile: '$(Build.ArtifactStagingDirectory)/DeploymentPackages/Web.zip'
       - task: ArchiveFiles@2
         inputs:
           rootFolderOrFile: '$(Pipeline.Workspace)/BuildOutput/ChatApi'
           includeRootFolder: false
           archiveType: zip
           archiveFile: '$(Build.ArtifactStagingDirectory)/DeploymentPackages/ChatApi.zip'
       - task: PublishPipelineArtifact@1
         inputs:
           targetPath: '$(Build.ArtifactStagingDirectory)/DeploymentPackages'
           artifact: DeploymentPackages
   ```
1. In the **VS Code terminal**, commit and push:

   ```powershell
   git add -- .ado\eshop-build-lab.yml
   git --no-pager diff --cached
   git commit -m "Add Copilot-assisted packaging stage"
   git push --set-upstream origin feature/copilot-package-ci
   ```

1. In **Azure DevOps > Pipelines > eshop-build-ado-lab > Run pipeline**, select `feature/copilot-package-ci` and run. Notice there is a new **Stage** called **Package**. Wait for the CI pipeline to complete both CI and Package stages successfully.
1. From the pipeline **Summary** tab, notice the **artifacts**, identified as **2 published**. Select the artifact object, which shows **BuildOutput** and **DeploymentPackages**.
1. Download **DeploymentPackages** by selecting **Download Artifacts** from the elipsis, and confirm `Web.zip` contains `Web.dll` at its root and `ChatApi.zip` contains `ChatApi.dll` at its root.
1. In **Azure DevOps**, select **Repos > Pull requests > New pull request**. Choose `feature/copilot-package-ci` as the source and `main` as the target. **Create** the PR without making any changes to it, and leave it open for the next task.

Copilot helped add a stage that packages the tested output from the same run.

## Task 4: Diagnose a packaging error with Copilot

1. Back in **VS Code**, open `.ado/eshop-build-lab.yml` on `feature/copilot-package-ci`. Find the second `ArchiveFiles@2` task, which creates `ChatApi.zip` (typically near line 71; line numbers can vary). Change its `rootFolderOrFile` (typically line 73) from:

   ```yaml
   rootFolderOrFile: '$(Pipeline.Workspace)/BuildOutput/ChatApi'
   ```

   to:

   ```yaml
   rootFolderOrFile: '$(Pipeline.Workspace)/BuildOutput/ChatApi-Missing'
   ```

   Leave the DLL check unchanged. Save the file update, and **commit** and **sync** the change to the existing PR using the VS Code Source Control pane. In the open PR view, notice it shows the new commit details.
1. In **Azure DevOps > Pipelines**, trigger a new pipeline run on `feature/copilot-package-ci`. Check that CI passes but Package fails because the ZIP source folder cannot be found.
1. In the failed run, open the packaging step (ArchiveFiles) log and copy the relevant error.
1. Back in **VS Code > Copilot Chat > Ask**, supply the sanitized error and current YAML. Ask for the cause and smallest correction. Prohibit removing packaging, suppressing failures or changing tests.
1. Check the diagnosis against the downloaded artifact path, then permit Copilot **Agent** mode to restore only the ZIP source path. Inspect the diff in **Source Control** and commit and push manually from the integrated terminal.
1. (Optional) In **Azure DevOps > Pipelines**, rerun on the feature branch. Confirm success.

You used real logs and Copilot assistance to repair a packaging error and verified the fix with a successful pipeline run.

## Task 5: Enable automatic CI and merge the change

1. In **VS Code > Copilot Chat**, on the existing feature branch, ask Copilot to propose a top-level `trigger` restricted to pushes to `main` affecting `src/**`, `tests/**`, `*.sln`, `global.json`, `**/*.props`, `**/*.targets`, `.editorconfig` or `.ado/eshop-build-lab.yml`. Preserve required build steps.
1. From the chat conversation where it suggests the Yaml snippet update, select **Apply in editor**; confirm the **Active editor - .ado\eshop-build-lab.yml**.
1. Inspect the change in **Source Control**, then **commit** and **sync** the pipeline update from the integrated PowerShell terminal.
1. In **Azure DevOps**, review and **complete** the PR after applicable checks pass, by selecting **Complete**. Leave **Merge (no fast forward)** as Merge type and confirm with **Complete Merge**.
1. In Azure DevOps, navigate to **Pipelines > eshop-build-ado-lab** and confirm an **automatic** CI run starts for the integrated `main` commit. This is because the **trigger** changes made earlier.

You performed a merge to `main`, which then automatically builds and packages Web and Chat.

## Exercise Summary

In this lab, you:

- Created an Azure Pipelines CI pipeline to build, test and publish the .NET 11 Web and Chat applications.
- Packaged the tested Web and ChatApi files as separate ZIP artifacts in a dependent stage.
- Used GitHub Copilot to generate pipeline steps and troubleshoot a packaging error.
- Merged the pipeline changes and verified automatic CI on `main`.

## Clean up

1. In **Azure DevOps**, disable the pipeline if keeping the project.
1. Delete only the dedicated lab project and local clone if no longer needed.
