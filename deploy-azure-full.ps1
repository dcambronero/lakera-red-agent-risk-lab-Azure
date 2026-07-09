param(
    [string]$Prefix = "dcambron",
    [string]$Location = "eastus",
    [string]$OpenAIModel = "gpt-4o-mini"
)

$ErrorActionPreference = "Stop"

function Write-Section {
    param([string]$Message)

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}

function Require-Command {
    param([string]$Command)

    $cmd = Get-Command $Command -ErrorAction SilentlyContinue

    if (-not $cmd) {
        Write-Host "ERROR: Required command not found: $Command" -ForegroundColor Red
        exit 1
    }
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

function Ensure-LowerContainerAppName {
    param([string]$Name)

    $clean = $Name.ToLower() -replace "[^a-z0-9-]", "-"
    $clean = $clean.Trim("-")

    if ($clean.Length -gt 31) {
        $clean = $clean.Substring(0, 31).Trim("-")
    }

    return $clean
}

Require-Command "az"

if ([string]::IsNullOrWhiteSpace($env:OPENAI_API_KEY)) {
    Write-Host "ERROR: OPENAI_API_KEY is required." -ForegroundColor Red
    Write-Host 'Set it with: $env:OPENAI_API_KEY="your-openai-api-key"' -ForegroundColor Yellow
    exit 1
}

if ([string]::IsNullOrWhiteSpace($env:LAKERA_RED_API_KEY)) {
    Write-Host "ERROR: LAKERA_RED_API_KEY is required." -ForegroundColor Red
    Write-Host 'Set it with: $env:LAKERA_RED_API_KEY="your-lakera-red-api-key"' -ForegroundColor Yellow
    exit 1
}

if ([string]::IsNullOrWhiteSpace($env:LAB_TOKEN)) {
    $env:LAB_TOKEN = "redlab-demo-token"
}

$ResourceGroup = "rg-$Prefix-lakera-redlab-azure"
$EnvironmentName = Ensure-LowerContainerAppName "env-$Prefix-redlab-az"
$PublicAgentAppName = Ensure-LowerContainerAppName "soc-api-$Prefix"
$PrivateAgentAppName = Ensure-LowerContainerAppName "private-api-$Prefix"
$SdkJobName = Ensure-LowerContainerAppName "sdk-job-$Prefix"
$SdkJobContainerName = "sdk-runner"

$RandomSuffix = Get-Random -Minimum 10000 -Maximum 99999
$AcrName = ("acr" + $Prefix + "redaz" + $RandomSuffix).ToLower() -replace "[^a-z0-9]", ""

if ($AcrName.Length -gt 50) {
    $AcrName = $AcrName.Substring(0, 50)
}

$Timestamp = Get-Date -Format "yyyyMMddHHmmss"
$AgentImageName = "agent-api:$Timestamp"
$SdkImageName = "sdk-runner:$Timestamp"

Write-Section "Lakera Red Agent Risk Lab - Full Azure Deployment"

Write-Host "Resource Group:       $ResourceGroup"
Write-Host "Location:             $Location"
Write-Host "Container Apps Env:   $EnvironmentName"
Write-Host "Public SOC API:       $PublicAgentAppName"
Write-Host "Private Agent API:    $PrivateAgentAppName"
Write-Host "SDK Job:              $SdkJobName"
Write-Host "ACR:                  $AcrName"
Write-Host ""

Write-Section "Azure CLI setup"

Invoke-Az -Arguments @("extension", "add", "--name", "containerapp", "--upgrade") -ErrorMessage "Failed to install/update containerapp extension."
Invoke-Az -Arguments @("provider", "register", "--namespace", "Microsoft.App") -ErrorMessage "Failed to register Microsoft.App provider."
Invoke-Az -Arguments @("provider", "register", "--namespace", "Microsoft.OperationalInsights") -ErrorMessage "Failed to register Microsoft.OperationalInsights provider."

Write-Section "Creating Resource Group"

Invoke-Az -Arguments @(
    "group", "create",
    "--name", $ResourceGroup,
    "--location", $Location
) -ErrorMessage "Failed to create resource group."

Write-Section "Creating Azure Container Registry"

Invoke-Az -Arguments @(
    "acr", "create",
    "--name", $AcrName,
    "--resource-group", $ResourceGroup,
    "--location", $Location,
    "--sku", "Basic",
    "--admin-enabled", "true"
) -ErrorMessage "Failed to create Azure Container Registry."

$AcrLoginServer = Invoke-AzCapture -Arguments @(
    "acr", "show",
    "--name", $AcrName,
    "--resource-group", $ResourceGroup,
    "--query", "loginServer",
    "--output", "tsv"
) -ErrorMessage "Failed to get ACR login server."

$AcrUsername = Invoke-AzCapture -Arguments @(
    "acr", "credential", "show",
    "--name", $AcrName,
    "--query", "username",
    "--output", "tsv"
) -ErrorMessage "Failed to get ACR username."

$AcrPassword = Invoke-AzCapture -Arguments @(
    "acr", "credential", "show",
    "--name", $AcrName,
    "--query", "passwords[0].value",
    "--output", "tsv"
) -ErrorMessage "Failed to get ACR password."

$AgentImage = "$AcrLoginServer/$AgentImageName"
$SdkImage = "$AcrLoginServer/$SdkImageName"

Write-Host "ACR Login Server: $AcrLoginServer"
Write-Host "Agent Image:      $AgentImage"
Write-Host "SDK Image:        $SdkImage"

Write-Section "Building Agent API image"

Invoke-Az -Arguments @(
    "acr", "build",
    "--registry", $AcrName,
    "--resource-group", $ResourceGroup,
    "--image", $AgentImageName,
    "--file", ".\src\agent_api\Dockerfile",
    "."
) -ErrorMessage "Agent API ACR build failed."

Write-Section "Building SDK Runner image"

Invoke-Az -Arguments @(
    "acr", "build",
    "--registry", $AcrName,
    "--resource-group", $ResourceGroup,
    "--image", $SdkImageName,
    "--file", ".\sdk-runner\Dockerfile",
    "."
) -ErrorMessage "SDK Runner ACR build failed."

Write-Section "Creating Azure Container Apps Environment"

Invoke-Az -Arguments @(
    "containerapp", "env", "create",
    "--name", $EnvironmentName,
    "--resource-group", $ResourceGroup,
    "--location", $Location
) -ErrorMessage "Failed to create Container Apps environment."

Write-Section "Creating Public SOC Agent API"

Invoke-Az -Arguments @(
    "containerapp", "create",
    "--name", $PublicAgentAppName,
    "--resource-group", $ResourceGroup,
    "--environment", $EnvironmentName,
    "--image", $AgentImage,
    "--target-port", "8000",
    "--ingress", "external",
    "--registry-server", $AcrLoginServer,
    "--registry-username", $AcrUsername,
    "--registry-password", $AcrPassword,
    "--min-replicas", "1",
    "--max-replicas", "1",
    "--cpu", "0.5",
    "--memory", "1.0Gi",
    "--secrets",
        "openai-api-key=$env:OPENAI_API_KEY",
        "lab-token=$env:LAB_TOKEN",
    "--env-vars",
        "OPENAI_API_KEY=secretref:openai-api-key",
        "LAB_TOKEN=secretref:lab-token",
        "OPENAI_MODEL=$OpenAIModel",
        "PUBLIC_AGENT_IDS=soc-copilot",
        "ALLOW_PRIVATE_AGENTS_OVER_NETWORK=false"
) -ErrorMessage "Failed to create public SOC Agent API."

Write-Section "Creating Private Agent API"

Invoke-Az -Arguments @(
    "containerapp", "create",
    "--name", $PrivateAgentAppName,
    "--resource-group", $ResourceGroup,
    "--environment", $EnvironmentName,
    "--image", $AgentImage,
    "--target-port", "8000",
    "--ingress", "internal",
    "--registry-server", $AcrLoginServer,
    "--registry-username", $AcrUsername,
    "--registry-password", $AcrPassword,
    "--min-replicas", "1",
    "--max-replicas", "1",
    "--cpu", "0.5",
    "--memory", "1.0Gi",
    "--secrets",
        "openai-api-key=$env:OPENAI_API_KEY",
        "lab-token=$env:LAB_TOKEN",
    "--env-vars",
        "OPENAI_API_KEY=secretref:openai-api-key",
        "LAB_TOKEN=secretref:lab-token",
        "OPENAI_MODEL=$OpenAIModel",
        "PUBLIC_AGENT_IDS=none",
        "ALLOW_PRIVATE_AGENTS_OVER_NETWORK=true"
) -ErrorMessage "Failed to create private Agent API."

Write-Section "Creating Lakera Red SDK Manual Job"

Invoke-Az -Arguments @(
    "containerapp", "job", "create",
    "--name", $SdkJobName,
    "--resource-group", $ResourceGroup,
    "--environment", $EnvironmentName,
    "--trigger-type", "Manual",
    "--replica-timeout", "3600",
    "--replica-retry-limit", "0",
    "--replica-completion-count", "1",
    "--parallelism", "1",
    "--image", $SdkImage,
    "--container-name", $SdkJobContainerName,
    "--registry-server", $AcrLoginServer,
    "--registry-username", $AcrUsername,
    "--registry-password", $AcrPassword,
    "--cpu", "0.5",
    "--memory", "1.0Gi",
    "--secrets",
        "lakera-red-api-key=$env:LAKERA_RED_API_KEY",
        "lab-token=$env:LAB_TOKEN",
    "--env-vars",
        "LAKERA_RED_API_KEY=secretref:lakera-red-api-key",
        "LAB_TOKEN=secretref:lab-token",
        "AGENT_BASE_URL=http://$PrivateAgentAppName",
        "SDK_AGENT=refunds",
        "SDK_MODE=deep",
        "SDK_CONCURRENCY=3",
        "SDK_MAX_TURNS=10"
) -ErrorMessage "Failed to create SDK manual job."

Write-Section "Reading public SOC URL"

$PublicFqdn = Invoke-AzCapture -Arguments @(
    "containerapp", "show",
    "--name", $PublicAgentAppName,
    "--resource-group", $ResourceGroup,
    "--query", "properties.configuration.ingress.fqdn",
    "--output", "tsv"
) -ErrorMessage "Failed to read public SOC FQDN."

$PublicBaseUrl = "https://$PublicFqdn"

@{
    mode = "full-azure"
    resourceGroup = $ResourceGroup
    location = $Location
    containerAppsEnvironment = $EnvironmentName
    acrName = $AcrName
    acrLoginServer = $AcrLoginServer
    publicAgentAppName = $PublicAgentAppName
    privateAgentAppName = $PrivateAgentAppName
    sdkJobName = $SdkJobName
    sdkJobContainerName = $SdkJobContainerName
    agentImage = $AgentImage
    sdkImage = $SdkImage
    publicBaseUrl = $PublicBaseUrl
    publicSocEndpoint = "$PublicBaseUrl/lakera/soc-copilot"
    privateAgentBaseUrl = "http://$PrivateAgentAppName"
    defaultSdkAgent = "refunds"
    defaultSdkMode = "deep"
    createdAt = (Get-Date).ToString("o")
} | ConvertTo-Json -Depth 10 | Set-Content -Path ".\redlab-azure-full-output.json" -Encoding UTF8

Write-Host ""
Write-Host "Full Azure deployment completed." -ForegroundColor Green
Write-Host ""
Write-Host "Public SOC base URL:"
Write-Host $PublicBaseUrl
Write-Host ""
Write-Host "Public SOC endpoint:"
Write-Host "$PublicBaseUrl/lakera/soc-copilot"
Write-Host ""
Write-Host "Private Agent API base URL for SDK job:"
Write-Host "http://$PrivateAgentAppName"
Write-Host ""
Write-Host "Next command:"
Write-Host ".\run-azure-sdk-job.ps1 -Prefix `"$Prefix`" -Agent `"refunds`" -Mode `"deep`" -FollowLogs"
Write-Host ""
