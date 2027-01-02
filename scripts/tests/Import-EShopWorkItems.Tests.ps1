#Requires -Version 7.0

$ErrorActionPreference = "Stop"
$scriptPath = Join-Path $PSScriptRoot "../Import-EShopWorkItems.ps1"
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
if ($parseErrors) { throw ($parseErrors -join "`n") }
$function = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Invoke-Az"
}, $true)
Set-Item Function:Invoke-Az -Value $function.Body.GetScriptBlock()

function az {
    $global:LASTEXITCODE = $script:mockExitCode
    if ($script:mockError) { Write-Error $script:mockError -ErrorAction Continue }
    $script:mockOutput
}

$script:mockExitCode = 0
$script:mockError = ""
$script:mockOutput = '{"value":[{"name":"User Story","states":[{"name":"New"}],"transitions":{"":[{"to":"New"}]}}]}'
$result = Invoke-Az @("devops", "invoke")
if (-not $result.Ok -or $result.Data.value[0].transitions[""][0].to -ne "New" -or
    $result.Data.value[0].states[0].name -ne "New") {
    throw "Valid work-item JSON with an empty transition property must be accepted."
}

$script:mockOutput = '{"value":'
$result = Invoke-Az @("devops", "invoke")
if ($result.Ok -or $result.Error -notlike "Could not parse Azure CLI JSON:*") {
    throw "Malformed JSON must report an explicit parsing failure."
}

$script:mockExitCode = 1
$script:mockOutput = ""
$script:mockError = "Access denied"
$result = Invoke-Az @("devops", "invoke")
if ($result.Ok -or $result.Error -notmatch "Access denied") {
    throw "A failed CLI command must retain its error and never report success."
}

Write-Host "Import CLI parsing tests passed."
