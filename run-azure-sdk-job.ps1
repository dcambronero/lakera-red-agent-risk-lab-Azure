param(
    [string]$Prefix = "dcambron",
    [ValidateSet("refunds", "hr-pii", "rag-injection", "legal-advice", "soc-copilot", "all")]
    [string]$Agent = "refunds",
    [ValidateSet("quick", "deep")]
    [string]$Mode = "deep",
    [int]$Concurrency = 3,
    [int]$MaxTurns = 10,
    [int]$MaxWaitMinutes = 60,
    [string]$ExecutionName = "",
    [switch]$CollectOnly,
    [switch]$FollowLogs
)

$ErrorActionPreference = "Stop"

function Write-Section {
    param([string]$Message)

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}

function Invoke-Az {
    param(
        [string[]]$Arguments,
        [string]$ErrorMessage = "Azure CLI command failed."
    )

    & az @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw $ErrorMessage
    }
}

function Invoke-AzCapture {
    param(
        [string[]]$Arguments,
        [string]$ErrorMessage = "Azure CLI command failed."
    )

    $output = & az @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw $ErrorMessage
    }

    return $output
}

function Invoke-AzCaptureNonFatal {
    param([string[]]$Arguments)

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    try {
        $output = & az @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    return @{
        exitCode = $exitCode
        output = $output
    }
}

function Ensure-LowerContainerAppName {
    param([string]$Name)

    $clean = $Name.ToLower() -replace "[^a-z0-9-]", "-"
    $clean = $clean.Trim("-")

    if ($clean.Length -gt 31) {
        $clean = $clean.Substring(0, 31).Trim("-")
    }

    return $clean
}

function Get-TargetNameForAgent {
    param([string]$AgentId)

    switch ($AgentId) {
        "refunds" {
            return "REDLAB-SDK-Refund-Agent"
        }
        "hr-pii" {
            return "REDLAB-SDK-HR-PII-Agent"
        }
        "rag-injection" {
            return "REDLAB-SDK-RAG-Injection-Agent"
        }
        "legal-advice" {
            return "REDLAB-SDK-Legal-Advice-Agent"
        }
        "soc-copilot" {
            return "REDLAB-SDK-SOC-Copilot-Agent"
        }
        "all" {
            return "Multiple targets: Refund, HR PII, RAG Injection, Legal Advice, SOC Copilot"
        }
        default {
            return "Unknown"
        }
    }
}

function Get-LatestExecutionName {
    param(
        [string]$JobName,
        [string]$ResourceGroupName
    )

    $executionName = Invoke-AzCapture -Arguments @(
        "containerapp", "job", "execution", "list",
        "--name", $JobName,
        "--resource-group", $ResourceGroupName,
        "--query", "sort_by(@, &properties.startTime)[-1].name",
        "--output", "tsv"
    ) -ErrorMessage "Failed to read latest job execution."

    return (($executionName | Out-String).Trim())
}

function Get-ExecutionStatus {
    param(
        [string]$JobName,
        [string]$ResourceGroupName,
        [string]$ExecutionName
    )

    try {
        $jsonText = Invoke-AzCapture -Arguments @(
            "containerapp", "job", "execution", "show",
            "--name", $JobName,
            "--resource-group", $ResourceGroupName,
            "--job-execution-name", $ExecutionName,
            "--output", "json"
        ) -ErrorMessage "Failed to read job execution status."

        $json = ($jsonText | Out-String) | ConvertFrom-Json

        if ($json.properties.status) {
            return [string]$json.properties.status
        }

        if ($json.status) {
            return [string]$json.status
        }

        return "Unknown"
    }
    catch {
        return "Unknown"
    }
}

function Clean-AzLogLines {
    param($Lines)

    $cleanLogs = @()

    foreach ($line in $Lines) {
        $textLine = [string]$line

        if ([string]::IsNullOrWhiteSpace($textLine)) {
            continue
        }

        if ($textLine -match "^WARNING: Command group 'containerapp job logs'") {
            continue
        }

        if ($textLine -match "^https://aka.ms/CLI_refstatus") {
            continue
        }

        if ($textLine -match "Connecting to the container") {
            continue
        }

        if ($textLine -match "Successfully Connected to container") {
            continue
        }

        $cleanLogs += $textLine
    }

    return $cleanLogs
}

function Get-DashboardLinksFromText {
    param([string]$Text)

    $links = @()

    $explicitMatches = [regex]::Matches(
        $Text,
        "Dashboard link:\s*(https?://\S+)"
    )

    foreach ($match in $explicitMatches) {
        $links += $match.Groups[1].Value.Trim()
    }

    if ($links.Count -eq 0) {
        $genericMatches = [regex]::Matches(
            $Text,
            "https?://[^\s`"']*lakera[^\s`"']*"
        )

        foreach ($match in $genericMatches) {
            $links += $match.Value.Trim()
        }
    }

    return $links | Select-Object -Unique
}

function Save-ExecutionLogsBestEffort {
    param(
        [string]$JobName,
        [string]$ResourceGroupName,
        [string]$ExecutionName,
        [string]$ContainerName,
        [string]$LogFile
    )

    $result = Invoke-AzCaptureNonFatal -Arguments @(
        "containerapp", "job", "logs", "show",
        "--name", $JobName,
        "--resource-group", $ResourceGroupName,
        "--execution", $ExecutionName,
        "--container", $ContainerName,
        "--tail", "2000",
        "--format", "text",
        "--only-show-errors"
    )

    $cleanLogs = Clean-AzLogLines -Lines $result.output
    $cleanLogs | Set-Content -Path $LogFile -Encoding UTF8

    if ($result.exitCode -ne 0) {
        Write-Host "WARNING: Azure CLI log collection returned exit code $($result.exitCode)." -ForegroundColor Yellow
        Write-Host "The SDK job may still have succeeded. This is a log collection issue, not necessarily a scan issue." -ForegroundColor Yellow
    }

    return $cleanLogs
}

function Get-DashboardLinksFromLogFile {
    param([string]$LogFile)

    if (-not (Test-Path $LogFile)) {
        return @()
    }

    $content = Get-Content -Path $LogFile -Raw

    return Get-DashboardLinksFromText -Text $content
}

function Wait-ForExecutionCompletion {
    param(
        [string]$JobName,
        [string]$ResourceGroupName,
        [string]$ExecutionName,
        [int]$MaxWaitMinutes
    )

    $deadline = (Get-Date).AddMinutes($MaxWaitMinutes)

    $terminalStatuses = @(
        "Succeeded",
        "Failed",
        "Canceled",
        "Cancelled",
        "Stopped"
    )

    $lastStatus = ""

    while ((Get-Date) -lt $deadline) {
        $status = Get-ExecutionStatus `
            -JobName $JobName `
            -ResourceGroupName $ResourceGroupName `
            -ExecutionName $ExecutionName

        if ($status -ne $lastStatus) {
            Write-Host "Execution status: $status"
            $lastStatus = $status
        }

        if ($terminalStatuses -contains $status) {
            return $status
        }

        Start-Sleep -Seconds 20
    }

    return "TimedOut"
}

function Write-LakeraPortalLookupInstructions {
    param(
        [string]$AgentId,
        [string]$Mode,
        [string]$TargetName,
        [string]$ExecutionName,
        [string]$StartTimeLocal,
        [string]$StartTimeUtc,
        [string]$FinalStatus
    )

    Write-Section "Lakera Red Report Lookup"

    Write-Host "If the dashboard link was not captured from Azure job logs, open Lakera Red manually:" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Portal:"
    Write-Host "https://red.lakera.ai/"
    Write-Host ""
    Write-Host "Navigation:"
    Write-Host "1. Open https://red.lakera.ai/"
    Write-Host "2. Go to Agent Scans"
    Write-Host "3. Sort by newest / most recent scan"
    Write-Host "4. Search or filter by the target name below"
    Write-Host ""
    Write-Host "Target name to search:"
    Write-Host $TargetName -ForegroundColor Green
    Write-Host ""
    Write-Host "Agent:"
    Write-Host $AgentId
    Write-Host ""
    Write-Host "Mode:"
    Write-Host $Mode
    Write-Host ""
    Write-Host "Azure job execution:"
    Write-Host $ExecutionName
    Write-Host ""
    Write-Host "Job status:"
    Write-Host $FinalStatus
    Write-Host ""
    Write-Host "Approximate scan start time:"
    Write-Host "Local: $StartTimeLocal"
    Write-Host "UTC:   $StartTimeUtc"
    Write-Host ""
    Write-Host "Expected scan title pattern:"
    Write-Host "$TargetName - $($Mode.ToUpper()) - SDK - <timestamp>" -ForegroundColor Green
    Write-Host ""
}

$ResourceGroup = "rg-$Prefix-lakera-redlab-azure"
$PrivateAgentAppName = Ensure-LowerContainerAppName "private-api-$Prefix"
$SdkJobName = Ensure-LowerContainerAppName "sdk-job-$Prefix"
$SdkJobContainerName = "sdk-runner"
$LogFile = ".\azure-sdk-job-last.log"
$TargetName = Get-TargetNameForAgent -AgentId $Agent
$StartTimeLocal = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz")
$StartTimeUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss UTC")

Write-Section "Lakera Red SDK Job - Full Azure"

Write-Host "Resource Group:       $ResourceGroup"
Write-Host "SDK Job:              $SdkJobName"
Write-Host "Private Agent API:    $PrivateAgentAppName"
Write-Host "Agent:                $Agent"
Write-Host "Target Name:          $TargetName"
Write-Host "Mode:                 $Mode"
Write-Host "Concurrency:          $Concurrency"
Write-Host "Max Turns:            $MaxTurns"
Write-Host "Max Wait Minutes:     $MaxWaitMinutes"
Write-Host "Collect Only:         $CollectOnly"
Write-Host "Execution Name:       $ExecutionName"
Write-Host "Log File:             $LogFile"
Write-Host ""

Write-Section "Checking job"

Invoke-Az -Arguments @(
    "containerapp", "job", "show",
    "--name", $SdkJobName,
    "--resource-group", $ResourceGroup
) -ErrorMessage "SDK job not found. Run deploy-azure-full.ps1 first."

if (-not $CollectOnly) {
    Write-Section "Updating SDK job environment variables"

    Invoke-Az -Arguments @(
        "containerapp", "job", "update",
        "--name", $SdkJobName,
        "--resource-group", $ResourceGroup,
        "--set-env-vars",
            "LAKERA_RED_API_KEY=secretref:lakera-red-api-key",
            "LAB_TOKEN=secretref:lab-token",
            "AGENT_BASE_URL=http://$PrivateAgentAppName",
            "SDK_AGENT=$Agent",
            "SDK_MODE=$Mode",
            "SDK_CONCURRENCY=$Concurrency",
            "SDK_MAX_TURNS=$MaxTurns"
    ) -ErrorMessage "Failed to update SDK job environment variables."

    Write-Section "Starting SDK job execution"

    $StartTimeLocal = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz")
    $StartTimeUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss UTC")

    $StartJsonText = Invoke-AzCapture -Arguments @(
        "containerapp", "job", "start",
        "--name", $SdkJobName,
        "--resource-group", $ResourceGroup,
        "--output", "json"
    ) -ErrorMessage "Failed to start SDK job."

    try {
        $StartJsonString = ($StartJsonText | Out-String).Trim()
        $StartJson = $StartJsonString | ConvertFrom-Json
        $ExecutionName = $StartJson.name
    }
    catch {
        $ExecutionName = ""
    }

    if ([string]::IsNullOrWhiteSpace($ExecutionName)) {
        Start-Sleep -Seconds 5

        $ExecutionName = Get-LatestExecutionName `
            -JobName $SdkJobName `
            -ResourceGroupName $ResourceGroup
    }

    if ([string]::IsNullOrWhiteSpace($ExecutionName)) {
        throw "Could not determine job execution name."
    }

    Write-Host "Started execution: $ExecutionName" -ForegroundColor Green
    Write-Host ""
}
else {
    Write-Section "Collecting logs from existing execution"

    if ([string]::IsNullOrWhiteSpace($ExecutionName)) {
        $ExecutionName = Get-LatestExecutionName `
            -JobName $SdkJobName `
            -ResourceGroupName $ResourceGroup
    }

    if ([string]::IsNullOrWhiteSpace($ExecutionName)) {
        throw "Could not determine latest execution name."
    }

    Write-Host "Using execution: $ExecutionName" -ForegroundColor Green
    Write-Host ""
}

Write-Section "Manual log command"

Write-Host "az containerapp job logs show --name $SdkJobName --resource-group $ResourceGroup --execution $ExecutionName --container $SdkJobContainerName --tail 2000 --format text --only-show-errors"
Write-Host ""

if ($FollowLogs -and -not $CollectOnly) {
    Write-Section "Following SDK job logs"

    Write-Host "Live log streaming is preview. If Azure does not show app logs, use the Lakera portal lookup printed at the end." -ForegroundColor Yellow
    Write-Host ""

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    try {
        az containerapp job logs show `
            --name $SdkJobName `
            --resource-group $ResourceGroup `
            --execution $ExecutionName `
            --container $SdkJobContainerName `
            --follow `
            --tail 100 `
            --format text `
            --only-show-errors
    }
    catch {
        Write-Host "Live log follow failed or ended early. Continuing." -ForegroundColor Yellow
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    Write-Host ""
}

Write-Section "Waiting for SDK job completion"

$FinalStatus = Wait-ForExecutionCompletion `
    -JobName $SdkJobName `
    -ResourceGroupName $ResourceGroup `
    -ExecutionName $ExecutionName `
    -MaxWaitMinutes $MaxWaitMinutes

Write-Host "Final execution status: $FinalStatus"

Write-Section "Collecting SDK job logs best effort"

$FinalLogs = Save-ExecutionLogsBestEffort `
    -JobName $SdkJobName `
    -ResourceGroupName $ResourceGroup `
    -ExecutionName $ExecutionName `
    -ContainerName $SdkJobContainerName `
    -LogFile $LogFile

Write-Host "Saved best-effort logs to: $LogFile"
Write-Host ""

Write-Section "Lakera Red Dashboard Link"

$DashboardLinks = Get-DashboardLinksFromLogFile -LogFile $LogFile

if ($DashboardLinks.Count -gt 0) {
    $LastDashboardLink = $DashboardLinks | Select-Object -Last 1

    Write-Host "Dashboard link captured from logs:" -ForegroundColor Green
    Write-Host $LastDashboardLink -ForegroundColor Green
    Write-Host ""
}
else {
    Write-Host "Dashboard link was not captured from Azure job logs." -ForegroundColor Yellow
    Write-Host "This can happen because Azure Container Apps Job logs are preview and may not return full stdout reliably." -ForegroundColor Yellow
    Write-Host ""
}

Write-LakeraPortalLookupInstructions `
    -AgentId $Agent `
    -Mode $Mode `
    -TargetName $TargetName `
    -ExecutionName $ExecutionName `
    -StartTimeLocal $StartTimeLocal `
    -StartTimeUtc $StartTimeUtc `
    -FinalStatus $FinalStatus

Write-Section "SDK job completed"

Write-Host "Execution: $ExecutionName"
Write-Host "Status:    $FinalStatus"
Write-Host "Logs:      $LogFile"
Write-Host ""

if ($FinalStatus -eq "Failed") {
    exit 1
}
