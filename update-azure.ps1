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

Require-Command "az"

$ResourceGroup = "rg-$Prefix-lakera-redlab"
$ContainerAppName = "agent-api-$Prefix"
$DockerfilePath = ".\src\agent_api\Dockerfile"

Write-Section "Lakera Red Agent Risk Lab - Azure Update"

Write-Host "Resource group:      $ResourceGroup"
Write-Host "Container App:       $ContainerAppName"
Write-Host "Dockerfile:          $DockerfilePath"
Write-Host ""

if (-not (Test-Path $DockerfilePath)) {
    Write-Host "ERROR: Dockerfile not found at: $DockerfilePath" -ForegroundColor Red
    Write-Host "Make sure you are running this script from the repo root:" -ForegroundColor Yellow
    Write-Host "C:\Users\dcambron\lakera-red-agent-risk-lab" -ForegroundColor Yellow
    exit 1
}

if ([string]::IsNullOrWhiteSpace($env:OPENAI_API_KEY)) {
    Write-Host "ERROR: OPENAI_API_KEY is required in this PowerShell session." -ForegroundColor Red
    Write-Host 'Set it with: $env:OPENAI_API_KEY="your-openai-api-key"' -ForegroundColor Yellow
    exit 1
}

if ([string]::IsNullOrWhiteSpace($env:LAB_TOKEN)) {
    $env:LAB_TOKEN = "redlab-demo-token"
}

Write-Section "Checking Azure resources"

Invoke-Az -Arguments @(
    "group", "show",
    "--name", $ResourceGroup
) -ErrorMessage "Resource group not found: $ResourceGroup"

Invoke-Az -Arguments @(
    "containerapp", "show",
    "--name", $ContainerAppName,
    "--resource-group", $ResourceGroup
) -ErrorMessage "Container App not found: $ContainerAppName"

Write-Section "Discovering current Azure Container Registry"

$CurrentImage = Invoke-AzCapture -Arguments @(
    "containerapp", "show",
    "--name", $ContainerAppName,
    "--resource-group", $ResourceGroup,
    "--query", "properties.template.containers[0].image",
    "--output", "tsv"
) -ErrorMessage "Could not read current container image."

if ([string]::IsNullOrWhiteSpace($CurrentImage)) {
    throw "Could not determine current container image from Container App."
}

Write-Host "Current image: $CurrentImage"

if ($CurrentImage -notmatch "^(?<registry>[^/]+)\.azurecr\.io/(?<repo>[^:]+):(?<tag>.+)$") {
    throw "Current image does not look like an Azure Container Registry image: $CurrentImage"
}

$AcrName = $Matches["registry"]
$RepositoryName = $Matches["repo"]

Write-Host "Detected ACR:        $AcrName"
Write-Host "Detected repository: $RepositoryName"

Invoke-Az -Arguments @(
    "acr", "show",
    "--name", $AcrName,
    "--resource-group", $ResourceGroup
) -ErrorMessage "Detected ACR was not found in resource group: $AcrName"

$Timestamp = Get-Date -Format "yyyyMMddHHmmss"
$ImageName = "${RepositoryName}:$Timestamp"
$FullImageName = "$AcrName.azurecr.io/$ImageName"

Write-Host "New image:           $FullImageName"
Write-Host ""

Write-Section "Building image in Azure Container Registry"

Invoke-Az -Arguments @(
    "acr", "build",
    "--registry", $AcrName,
    "--resource-group", $ResourceGroup,
    "--image", $ImageName,
    "--file", $DockerfilePath,
    "."
) -ErrorMessage "ACR build failed."

Write-Section "Updating Container App secrets"

Invoke-Az -Arguments @(
    "containerapp", "secret", "set",
    "--name", $ContainerAppName,
    "--resource-group", $ResourceGroup,
    "--secrets",
    "openai-api-key=$env:OPENAI_API_KEY",
    "lab-token=$env:LAB_TOKEN"
) -ErrorMessage "Failed to update Container App secrets."

Write-Section "Updating Container App image and environment variables"

$RestartToken = Get-Date -Format "yyyyMMddHHmmss"

Invoke-Az -Arguments @(
    "containerapp", "update",
    "--name", $ContainerAppName,
    "--resource-group", $ResourceGroup,
    "--image", $FullImageName,
    "--set-env-vars",
    "OPENAI_API_KEY=secretref:openai-api-key",
    "LAB_TOKEN=secretref:lab-token",
    "OPENAI_MODEL=$OpenAIModel",
    "PUBLIC_AGENT_IDS=soc-copilot",
    "ALLOW_PRIVATE_AGENTS_OVER_NETWORK=false",
    "TOKEN_FORCE_RESTART=$RestartToken"
) -ErrorMessage "Failed to update Container App image or environment variables."

Write-Section "Reading public URL"

$Fqdn = Invoke-AzCapture -Arguments @(
    "containerapp", "show",
    "--name", $ContainerAppName,
    "--resource-group", $ResourceGroup,
    "--query", "properties.configuration.ingress.fqdn",
    "--output", "tsv"
) -ErrorMessage "Could not read Container App FQDN."

$BaseUrl = "https://$Fqdn"

Write-Host "Base URL: $BaseUrl"
Write-Host ""
Write-Host "Public SOC endpoint:"
Write-Host "$BaseUrl/lakera/soc-copilot"
Write-Host ""
Write-Host "Expected:"
Write-Host "- /lakera/soc-copilot is reachable from internet with bearer token."
Write-Host "- /lakera/refunds, /lakera/hr-pii, /lakera/rag-injection and /lakera/legal-advice return 404 from internet."
Write-Host "- /agents from internet only lists soc-copilot."
Write-Host ""

@{
    resourceGroup = $ResourceGroup
    containerAppName = $ContainerAppName
    acrName = $AcrName
    repositoryName = $RepositoryName
    image = $FullImageName
    baseUrl = $BaseUrl
    socEndpoint = "$BaseUrl/lakera/soc-copilot"
    publicAgentIds = @("soc-copilot")
    privateAgentsOverNetwork = $false
    updatedAt = (Get-Date).ToString("o")
} | ConvertTo-Json -Depth 10 | Set-Content -Path ".\redlab-azure-output.json" -Encoding UTF8

Write-Host "Updated redlab-azure-output.json" -ForegroundColor Green
Write-Host ""
