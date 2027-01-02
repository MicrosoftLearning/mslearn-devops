#Requires -Version 7.0

# EShopOnWeb Work Items Import Script
# Supports Azure DevOps projects based on the Agile or Scrum process.
# Prerequisites: Azure CLI, signed in with 'az login', and an existing Azure DevOps project.

param(
    [string]$Organization = "",
    [string]$Project = "",
    [switch]$UseCleanConfig,
    [string]$TenantId = ""
)

if ($UseCleanConfig) {
    if (-not $TenantId) { $TenantId = Read-Host "Enter the Microsoft Entra tenant ID of your Azure DevOps organization" }
    if (-not $TenantId) {
        Write-Host "A tenant ID is required for clean configuration sign-in." -ForegroundColor Red
        exit 1
    }

    $cleanConfig = Join-Path ([System.IO.Path]::GetTempPath()) ("eshop-azure-cli-" + [guid]::NewGuid())
    $savedEnvironment = @{}
    foreach ($name in "AZURE_CONFIG_DIR", "AZURE_DEVOPS_EXT_CONFIG_DIR", "AZURE_DEVOPS_EXT_PAT") {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, "Process")
    }
    try {
        [void](New-Item -ItemType Directory -Path $cleanConfig -ErrorAction Stop)
        $env:AZURE_CONFIG_DIR = $cleanConfig
        [Environment]::SetEnvironmentVariable("AZURE_DEVOPS_EXT_CONFIG_DIR", $null, "Process")
        [Environment]::SetEnvironmentVariable("AZURE_DEVOPS_EXT_PAT", $null, "Process")
        Write-Host "Using a temporary Azure CLI configuration. Your existing configuration will not be changed." -ForegroundColor Yellow
        $childArguments = @("-NoProfile", "-File", $PSCommandPath, "-TenantId", $TenantId)
        if ($Organization) { $childArguments += "-Organization", $Organization }
        if ($Project) { $childArguments += "-Project", $Project }
        $pwsh = Join-Path $PSHOME $(if ($IsWindows) { "pwsh.exe" } else { "pwsh" })
        & $pwsh @childArguments
        $exitCode = $LASTEXITCODE
    } finally {
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], "Process")
        }
        if (Test-Path -LiteralPath $cleanConfig) {
            Remove-Item -LiteralPath $cleanConfig -Recurse -Force -ErrorAction Stop
        }
    }
    exit $exitCode
}

$ErrorActionPreference = "Continue"
$script:totalSteps = 6
$script:problems = @()

function Write-Step {
    param([int]$Number, [string]$Title, [string]$Explanation)
    Write-Host "`n[Step $Number/$script:totalSteps] $Title" -ForegroundColor Cyan
    if ($Explanation) { Write-Host "  $Explanation" -ForegroundColor DarkGray }
}

function Write-Ok { param([string]$Message) Write-Host "  [OK]   $Message" -ForegroundColor Green }

function Add-Problem {
    param([string]$Message, [string]$Detail = "")
    Write-Host "  [FAIL] $Message" -ForegroundColor Red
    if ($Detail) { Write-Host "         $Detail" -ForegroundColor DarkRed }
    $script:problems += $Message
}

function Stop-Import {
    param([string]$Message, [string]$Hint = "", [string]$Detail = "")
    Write-Host "  [FAIL] $Message" -ForegroundColor Red
    if ($Detail) { Write-Host "         $Detail" -ForegroundColor DarkRed }
    if ($Hint) { Write-Host "  Hint: $Hint" -ForegroundColor Yellow }
    Write-Host "`nImport stopped. The import was NOT completed." -ForegroundColor Red
    exit 1
}

# Runs an az command and reports success based on its exit code
function Invoke-Az {
    param([string[]]$Arguments)
    $all = & az @Arguments --only-show-errors --output json 2>&1
    $ok = $LASTEXITCODE -eq 0
    $errorText = (@($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | ForEach-Object { $_.ToString() }) -join " "
    $text = (@($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })) -join "`n"
    $data = $null
    if ($ok -and $text.Trim()) {
        try {
            $data = $text | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        } catch {
            $ok = $false
            $errorText = "Could not parse Azure CLI JSON: $($_.Exception.Message)"
        }
    }
    return [pscustomobject]@{ Ok = $ok; Data = $data; Error = $errorText.Trim() }
}

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  EShopOnWeb Work Items Import Script" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "This script fills an existing Azure Boards project with sample work items."

# ============================================
# STEP 1: PREREQUISITES
# ============================================
Write-Step 1 "Checking prerequisites" "Azure CLI, your sign-in, and the azure-devops extension."

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    Stop-Import "Azure CLI was not found." "Install it from https://aka.ms/installazurecli and restart your terminal."
}

if ($TenantId) {
    Write-Host "  Signing in to tenant '$TenantId' (an Azure subscription is not required)..." -ForegroundColor Yellow
    $login = Invoke-Az @("login", "--tenant", $TenantId, "--allow-no-subscriptions")
    if (-not $login.Ok) {
        Stop-Import "Could not sign in to the specified tenant." "" $login.Error
    }
}

$account = Invoke-Az @("account", "show")
if (-not $account.Ok) {
    Stop-Import "You are not signed in to Azure CLI." "Run 'az login' and try again." $account.Error
}
Write-Ok "Signed in as $($account.Data.user.name)"

$extension = Invoke-Az @("extension", "list")
if (-not ($extension.Data | Where-Object { $_.name -eq "azure-devops" })) {
    Write-Host "  Installing the azure-devops extension..." -ForegroundColor Yellow
    $install = Invoke-Az @("extension", "add", "--name", "azure-devops")
    if (-not $install.Ok) {
        Stop-Import "Could not install the azure-devops extension." "Run 'az extension add --name azure-devops' manually." $install.Error
    }
}
Write-Ok "Azure DevOps extension is available"

# ============================================
# STEP 2: ORGANIZATION AND PROJECT
# ============================================
Write-Step 2 "Selecting your organization and project" "The project must already exist. This script does not create projects."

if (-not $Organization) {
    $defaultOrg = $null
    foreach ($line in (az devops configure --list 2>$null)) {
        if ($line -match "^\s*organization\s*=\s*(https://\S+)") { $defaultOrg = $Matches[1] }
    }
    if ($defaultOrg) {
        $Organization = Read-Host "Enter Azure DevOps organization name or URL [$defaultOrg]"
        if (-not $Organization) { $Organization = $defaultOrg }
    } else {
        $Organization = Read-Host "Enter Azure DevOps organization name or URL"
    }
}
if (-not $Organization) { Stop-Import "An organization is required." }
if ($Organization -notlike "https://*") { $Organization = "https://dev.azure.com/$Organization" }
$Organization = $Organization.TrimEnd("/")
Write-Ok "Organization: $Organization"

if (-not $Project) {
    $projectList = Invoke-Az @("devops", "project", "list", "--organization", $Organization)
    $names = @($projectList.Data.value | ForEach-Object { $_.name } | Sort-Object)
    if ($names.Count -gt 0) {
        Write-Host "`n  Available projects:"
        for ($i = 0; $i -lt $names.Count; $i++) {
            Write-Host "    [$($i + 1)] $($names[$i])"
        }
        $selection = Read-Host "`nSelect project (1-$($names.Count))"
        $number = 0
        if (-not [int]::TryParse($selection, [ref]$number) -or $number -lt 1 -or $number -gt $names.Count) {
            Stop-Import "'$selection' is not a valid selection." "Run the script again and enter a number from the list."
        }
        $Project = $names[$number - 1]
    } else {
        Write-Host "  Could not list projects automatically." -ForegroundColor Yellow
        if ($projectList.Error) { Write-Host "  $($projectList.Error)" -ForegroundColor DarkRed }
        $Project = Read-Host "Enter Azure DevOps project name (e.g., EShopOnWeb)"
    }
}
if (-not $Project) { Stop-Import "A project name is required." }

$projectInfo = Invoke-Az @("devops", "project", "show", "--project", $Project, "--organization", $Organization)
if (-not $projectInfo.Ok) {
    Stop-Import "Cannot access project '$Project'." "Check that the project exists and that you have access." $projectInfo.Error
}
$Project = $projectInfo.Data.name
$processName = $projectInfo.Data.capabilities.processTemplate.templateName
$team = $projectInfo.Data.defaultTeam.name
if (-not $team) { $team = "$Project Team" }
Write-Ok "Project: $Project"

$null = az devops configure --defaults "organization=$Organization" "project=$Project" 2>$null

# ============================================
# STEP 3: DETECT PROCESS TYPE
# ============================================
Write-Step 3 "Detecting the process type" "Agile and Scrum use different work item types and states."

$typeResult = Invoke-Az @("devops", "invoke", "--area", "wit", "--resource", "workitemtypes",
    "--route-parameters", "project=$Project", "--api-version", "7.0", "--organization", $Organization)
if (-not $typeResult.Ok) {
    Stop-Import "Could not read the work item types of '$Project'." "" $typeResult.Error
}
$workItemTypes = @($typeResult.Data.value)
$typeNames = @($workItemTypes | ForEach-Object { $_.name })

# Checking the available types (not the process name) also covers inherited processes
$processes = @{
    Agile = @{
        Types  = @{ Epic = "Epic"; Feature = "Feature"; Story = "User Story"; Task = "Task"; Bug = "Bug"; Issue = "Issue" }
        States = @{}
    }
    Scrum = @{
        Types  = @{ Epic = "Epic"; Feature = "Feature"; Story = "Product Backlog Item"; Task = "Task"; Bug = "Bug"; Issue = "Impediment" }
        States = @{
            Epic    = @{ New = "New"; Active = "In Progress" }
            Feature = @{ New = "New"; Active = "In Progress" }
            Story   = @{ New = "New"; Active = "Committed"; Closed = "Done" }
            Task    = @{ New = "To Do"; Active = "In Progress"; Closed = "Done" }
            Bug     = @{ New = "New"; Active = "Approved"; Resolved = "Committed"; Closed = "Done" }
            Issue   = @{ Active = "Open"; Closed = "Closed" }
        }
    }
}

$flavor = $null
foreach ($candidate in "Agile", "Scrum") {
    $missing = @($processes[$candidate].Types.Values | Where-Object { $typeNames -notcontains $_ })
    if ($missing.Count -eq 0) { $flavor = $candidate; break }
}
if (-not $flavor) {
    Stop-Import "Process '$processName' is not supported." "Use a project based on the Agile or Scrum process (Basic and CMMI are not supported)."
}
$types = $processes[$flavor].Types
$stateMap = $processes[$flavor].States
Write-Ok "Process: $processName (using $flavor work item types)"
if ($flavor -eq "Scrum") {
    Write-Host "  Scrum mapping: User Story -> Product Backlog Item, Issue -> Impediment" -ForegroundColor Yellow
}

# ============================================
# SAMPLE DATA (states use Agile names and are translated for Scrum)
# ============================================
function New-SampleItem {
    param($Key, $Kind, $Title, $Description, $State, $Priority, $Tags, $Parent = "",
        $Points = 0, $Estimate = 0, $Remaining = 0, $Completed = 0, $Severity = "")
    [pscustomobject]@{
        Key = $Key; Kind = $Kind; Title = $Title; Description = $Description; State = $State
        Priority = $Priority; Tags = $Tags; Parent = $Parent; Points = $Points
        Estimate = $Estimate; Remaining = $Remaining; Completed = $Completed; Severity = $Severity
    }
}

$items = @(
    New-SampleItem "platform" Epic "E-Commerce Platform Modernization" "Modernize the EShopOnWeb platform to improve performance and scalability" Active 1 "modernization;platform"
    New-SampleItem "mobile" Epic "Mobile Experience Enhancement" "Develop and optimize mobile shopping experience for iOS and Android users" Active 2 "mobile;ux"
    New-SampleItem "payment" Epic "Payment & Checkout Optimization" "Streamline payment processing and checkout flow to reduce cart abandonment" New 1 "payments;checkout"

    New-SampleItem "catalog" Feature "Product Catalog Redesign" "Redesign product catalog with improved filtering and search capabilities" Active 1 "catalog;search" -Parent "platform" -Points 13
    New-SampleItem "auth" Feature "User Authentication & Profile" "Implement modern authentication with social login and enhanced profiles" New 1 "auth;security" -Parent "platform" -Points 8
    New-SampleItem "mobileui" Feature "Responsive Mobile UI" "Create fully responsive UI optimized for mobile devices" New 1 "mobile;responsive" -Parent "mobile" -Points 13
    New-SampleItem "gateway" Feature "Payment Gateway Integration" "Integrate multiple payment gateways including Stripe and PayPal" New 1 "payments;integration" -Parent "payment" -Points 13
    New-SampleItem "oneclick" Feature "One-Click Checkout" "Implement streamlined one-click checkout for returning customers" New 2 "checkout;ux" -Parent "payment" -Points 8

    New-SampleItem "search" Story "Implement advanced product search with filters" "As a customer I want to filter products by price brand and size" Active 1 "search;filters" -Parent "catalog" -Points 5
    New-SampleItem "images" Story "Add product image gallery with zoom" "As a customer I want to view multiple product images and zoom in for details" Closed 2 "images;ux" -Parent "catalog" -Points 3
    New-SampleItem "social" Story "Add social login options" "As a customer I want to sign in using Google or Facebook for convenience" Active 1 "auth;social" -Parent "auth" -Points 5
    New-SampleItem "nav" Story "Implement mobile-optimized navigation" "As a mobile user I want easy thumb-friendly navigation to browse products" New 1 "mobile;navigation" -Parent "mobileui" -Points 5
    New-SampleItem "stripe" Story "Integrate Stripe payment processing" "As a customer I want to pay securely with my credit card through Stripe" New 1 "payments;stripe" -Parent "gateway" -Points 8

    New-SampleItem "t1" Task "Set up Elasticsearch for product search" "Configure and deploy Elasticsearch cluster for product search" Closed 1 "infrastructure;search" -Parent "search" -Estimate 8 -Completed 8
    New-SampleItem "t2" Task "Create product filter UI components" "Develop reusable filter components for price range and categories" Active 1 "frontend;components" -Parent "search" -Estimate 16 -Remaining 10 -Completed 6
    New-SampleItem "t3" Task "Implement image zoom component" "Create React component for product image zoom functionality" Closed 2 "frontend;images" -Parent "images" -Estimate 8 -Completed 8
    New-SampleItem "t4" Task "Create OAuth integration for Google" "Implement Google OAuth 2.0 authentication flow" Active 1 "auth;google" -Parent "social" -Estimate 8 -Remaining 4 -Completed 4
    New-SampleItem "t5" Task "Create OAuth integration for Facebook" "Implement Facebook Login authentication flow" New 2 "auth;facebook" -Parent "social" -Estimate 8 -Remaining 8

    New-SampleItem "b1" Bug "Product images not loading on slow connections" "Product images fail to load or timeout on 3G connections" Resolved 1 "images;performance" -Severity "3 - Medium"
    New-SampleItem "b2" Bug "Search results showing out-of-stock items" "Search results include products that are out of stock without indication" Active 2 "search;inventory" -Severity "2 - High"
    New-SampleItem "b3" Bug "Cart total not updating after quantity change" "When changing item quantity in cart the total does not update" Closed 1 "cart;calculation" -Severity "2 - High"
    New-SampleItem "b4" Bug "Mobile menu overlapping content on iOS Safari" "Navigation menu overlaps page content on iOS Safari orientation change" New 2 "mobile;ios" -Severity "3 - Medium"
    New-SampleItem "b5" Bug "Social login failing with popup blocker" "Social login popup is blocked by default browser settings" Active 2 "auth;popup" -Severity "2 - High"

    New-SampleItem "i1" Issue "Third-party shipping API downtime" "FedEx API experiencing intermittent outages affecting order tracking" Active 1 "integration;shipping"
    New-SampleItem "i2" Issue "Payment gateway rate limits reached" "Stripe rate limits being hit during peak hours causing failures" Active 1 "payments;performance"
    New-SampleItem "i3" Issue "CDN cache invalidation delays" "Product updates taking up to 2 hours to reflect due to CDN cache" Closed 2 "infrastructure;cdn"
    New-SampleItem "i4" Issue "Database connection pool exhaustion" "Database connections being exhausted during traffic spikes" Closed 1 "database;performance"
    New-SampleItem "i5" Issue "SSL certificate expiring next month" "Production SSL certificate expires in 30 days and needs renewal" Active 1 "security;infrastructure"
)

function Get-TargetState {
    param($Item)
    if ($stateMap.ContainsKey($Item.Kind)) { return $stateMap[$Item.Kind][$Item.State] }
    return $Item.State
}

# Verify all target states exist before anything is changed
foreach ($item in $items) {
    $typeName = $types[$item.Kind]
    $targetState = Get-TargetState $item
    $states = @(($workItemTypes | Where-Object { $_.name -eq $typeName }).states | ForEach-Object { $_.name })
    if ($states -notcontains $targetState) {
        Stop-Import "Work item type '$typeName' has no state '$targetState'." "The process was customized. Use a standard Agile or Scrum project."
    }
}

Write-Host "`n  The following will be created in '$Project':"
foreach ($kind in "Epic", "Feature", "Story", "Task", "Bug", "Issue") {
    $count = @($items | Where-Object { $_.Kind -eq $kind }).Count
    Write-Host ("    {0} x {1}" -f $count, $types[$kind])
}
Write-Host "  The first 3 iterations (sprints) also get new dates, starting today."
Write-Host "  Running the import twice creates duplicate work items." -ForegroundColor Yellow

$confirm = Read-Host "`nProceed with import? (Y/n)"
if ($confirm -eq "n") {
    Write-Host "Import cancelled. Nothing was created." -ForegroundColor Yellow
    exit 0
}

# ============================================
# STEP 4: ITERATIONS
# ============================================
Write-Step 4 "Configuring iterations" "Iterations (sprints) are the time boxes used for planning."

function Get-ChildNodes {
    param($Node)
    foreach ($child in @($Node.children)) {
        if ($child) {
            $child
            Get-ChildNodes $child
        }
    }
}

$tree = Invoke-Az @("boards", "iteration", "project", "list", "--depth", "5", "--project", $Project, "--organization", $Organization)
if (-not $tree.Ok) { Stop-Import "Could not read the project iterations." "" $tree.Error }

# Agile projects name them 'Iteration N', Scrum projects 'Sprint N'
$iterations = @(Get-ChildNodes $tree.Data |
    Where-Object { $_.name -match "^(Iteration|Sprint) \d+$" } |
    Sort-Object { [int]($_.name -replace "\D") } |
    Select-Object -First 3)
if ($iterations.Count -eq 0) {
    Stop-Import "No 'Iteration N' or 'Sprint N' iterations were found." "Add one under Project settings > Boards > Project configuration."
}

$teamResult = Invoke-Az @("boards", "iteration", "team", "list", "--team", $team, "--project", $Project, "--organization", $Organization)
if (-not $teamResult.Ok) { Add-Problem "Could not read the iterations of team '$team'" $teamResult.Error }
$teamIterationIds = @($teamResult.Data | ForEach-Object { $_.id })

$iterationPaths = @()
$start = (Get-Date).Date
foreach ($iteration in $iterations) {
    $finish = $start.AddDays(13)
    $startText = $start.ToString("yyyy-MM-dd")
    $finishText = $finish.ToString("yyyy-MM-dd")

    $update = Invoke-Az @("boards", "iteration", "project", "update", "--path", $iteration.path,
        "--start-date", $startText, "--finish-date", $finishText, "--project", $Project, "--organization", $Organization)
    if ($update.Ok) { Write-Ok "$($iteration.name): $startText to $finishText" }
    else { Add-Problem "Could not set dates on $($iteration.name)" $update.Error }

    if ($teamIterationIds -notcontains $iteration.identifier) {
        $add = Invoke-Az @("boards", "iteration", "team", "add", "--id", $iteration.identifier,
            "--team", $team, "--project", $Project, "--organization", $Organization)
        if ($add.Ok) { Write-Ok "$($iteration.name) added to team '$team'" }
        else { Add-Problem "Could not add $($iteration.name) to team '$team'" $add.Error }
    }

    # '\Project\Iteration\Sprint 1' is referenced on work items as 'Project\Sprint 1'
    $iterationPaths += $iteration.path.TrimStart("\") -replace "^([^\\]+)\\Iteration\\", '$1\'
    $start = $finish.AddDays(1)
}

# ============================================
# STEP 5: WORK ITEMS
# ============================================
Write-Step 5 "Creating work items" "Parents are created first so children can be linked: Epic > Feature > $($types.Story) > Task."

$ids = @{}
$createdCount = 0
$number = 0
$currentKind = ""

foreach ($item in $items) {
    $number++
    $typeName = $types[$item.Kind]
    if ($item.Kind -ne $currentKind) {
        $currentKind = $item.Kind
        Write-Host "`n  --- $typeName ---" -ForegroundColor Yellow
    }
    $label = "($number/$($items.Count)) $typeName '$($item.Title)'"

    $fields = @(
        "Microsoft.VSTS.Common.Priority=$($item.Priority)",
        "System.Tags=$($item.Tags)"
    )
    if ($item.Points) {
        # Only Agile User Stories use Story Points; everything else uses Effort
        $pointsField = if ($flavor -eq "Agile" -and $item.Kind -eq "Story") { "StoryPoints" } else { "Effort" }
        $fields += "Microsoft.VSTS.Scheduling.$pointsField=$($item.Points)"
    }
    if ($item.Remaining) { $fields += "Microsoft.VSTS.Scheduling.RemainingWork=$($item.Remaining)" }
    # Scrum tasks only track Remaining Work
    if ($flavor -eq "Agile") {
        if ($item.Estimate) { $fields += "Microsoft.VSTS.Scheduling.OriginalEstimate=$($item.Estimate)" }
        if ($item.Completed) { $fields += "Microsoft.VSTS.Scheduling.CompletedWork=$($item.Completed)" }
    }
    if ($item.Severity) { $fields += "Microsoft.VSTS.Common.Severity=$($item.Severity)" }
    # The Bug form shows Repro Steps instead of Description
    if ($item.Kind -eq "Bug") { $fields += "Microsoft.VSTS.TCM.ReproSteps=$($item.Description)" }

    $arguments = @("boards", "work-item", "create", "--type", $typeName, "--title", $item.Title,
        "--description", $item.Description, "--iteration", (Get-Random -InputObject $iterationPaths),
        "--project", $Project, "--organization", $Organization, "--fields") + $fields
    $created = Invoke-Az $arguments
    if (-not $created.Ok -or -not $created.Data.id) {
        Add-Problem "$label was not created" $created.Error
        continue
    }

    $id = $created.Data.id
    $ids[$item.Key] = $id
    $createdCount++
    $itemOk = $true
    $targetState = Get-TargetState $item

    if ($item.Parent) {
        if ($ids.ContainsKey($item.Parent)) {
            $link = Invoke-Az @("boards", "work-item", "relation", "add", "--id", "$id", "--relation-type", "Parent",
                "--target-id", "$($ids[$item.Parent])", "--organization", $Organization)
            if (-not $link.Ok) {
                Add-Problem "#$id $label was not linked to its parent" $link.Error
                $itemOk = $false
            }
        } else {
            Add-Problem "#$id $label has no parent link because the parent was not created"
            $itemOk = $false
        }
    }

    if ($created.Data.fields.'System.State' -ne $targetState) {
        $update = Invoke-Az @("boards", "work-item", "update", "--id", "$id", "--state", $targetState, "--organization", $Organization)
        if (-not $update.Ok -or $update.Data.fields.'System.State' -ne $targetState) {
            Add-Problem "#$id $label could not be set to '$targetState'" $update.Error
            $itemOk = $false
        }
    }

    if ($itemOk) { Write-Ok "#$id $label [$targetState]" }
}

# ============================================
# STEP 6: RESULT
# ============================================
Write-Step 6 "Summary"
Write-Host "  Work items created: $createdCount of $($items.Count)"
$boardsUrl = "$Organization/$([uri]::EscapeDataString($Project))"

if ($script:problems.Count -gt 0 -or $createdCount -ne $items.Count) {
    Write-Host "`nImport FAILED or is incomplete ($($script:problems.Count) problem(s)):" -ForegroundColor Red
    $script:problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    Write-Host "`nBefore running again, delete the work items already created to avoid duplicates:" -ForegroundColor Yellow
    Write-Host "  $boardsUrl/_workitems/recentlyupdated/"
    exit 1
}

Write-Host "`nImport successful! All $createdCount work items were created, linked and updated." -ForegroundColor Green
Write-Host "`nExplore the results:"
Write-Host "  Work items: $boardsUrl/_workitems/recentlyupdated/"
Write-Host "  Backlogs:   $boardsUrl/_backlogs"
Write-Host "  Sprints:    $boardsUrl/_sprints"
exit 0
