param(
    [string]$Prefix = "redlab",
    [string]$Location = "eastus",
    [string]$OpenAIModel = "gpt-4o-mini",
    [int]$MinReplicas = 1,
    [int]$MaxReplicas = 1
)

$ErrorActionPreference = "Stop"

function Write-Section {
    param([string]$Message)
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}

function Normalize-For-AzureName {
    param(
        [string]$Value,
        [int]$MaxLength = 24,
        [switch]$AllowHyphen
    )

    $normalized = $Value.ToLower()

    if ($AllowHyphen) {
        $normalized = $normalized -replace '[^a-z0-9-]', '-'
        $normalized = $normalized -replace '-+', '-'
        $normalized = $normalized.Trim('-')
    }
    else {
        $normalized = $normalized -replace '[^a-z0-9]', ''
    }

    if ([string]::IsNullOrWhiteSpace($normalized)) {
        $normalized = "redlab"
    }

    if ($normalized.Length -gt $MaxLength) {
        $normalized = $normalized.Substring(0, $MaxLength)
    }

    return $normalized
}

function Require-Command {
    param([string]$Command)

    $cmd = Get-Command $Command -ErrorAction SilentlyContinue

    if (-not $cmd) {
        Write-Host "ERROR: Required command not found: $Command" -ForegroundColor Red
        Write-Host "Install Azure CLI with:" -ForegroundColor Yellow
        Write-Host "winget install -e --id Microsoft.AzureCLI" -ForegroundColor Yellow
        exit 1
    }
}

function Require-EnvironmentVariable {
    param([string]$Name)

    $value = [Environment]::GetEnvironmentVariable($Name, "Process")

    if ([string]::IsNullOrWhiteSpace($value)) {
        Write-Host "ERROR: Environment variable $Name is required." -ForegroundColor Red
        Write-Host "Set it in PowerShell before running this script:" -ForegroundColor Yellow
        Write-Host "`$env:$Name=`"your-value-here`"" -ForegroundColor Yellow
        exit 1
    }
}

Write-Section "Lakera Red Agent Risk Lab - Azure Deployment"

Require-Command "az"
Require-EnvironmentVariable "OPENAI_API_KEY"
Require-EnvironmentVariable "LAB_TOKEN"

$SafePrefix = Normalize-For-AzureName -Value $Prefix -MaxLength 14 -AllowHyphen
$AcrPrefix = Normalize-For-AzureName -Value $Prefix -MaxLength 12
$RandomSuffix = Get-Random -Minimum 10000 -Maximum 99999

$ResourceGroup = "rg-$SafePrefix-lakera-redlab"
$AcrName = "acr$($AcrPrefix)red$RandomSuffix"
$ContainerAppEnv = "cae-$SafePrefix-redlab"
$ContainerAppName = "agent-api-$SafePrefix"
$ImageName = "lakera-red-agent-api:latest"
$OutputFile = ".\redlab-azure-output.json"

Write-Host "Prefix:              $Prefix"
Write-Host "Safe prefix:         $SafePrefix"
Write-Host "Location:            $Location"
Write-Host "Resource group:      $ResourceGroup"
Write-Host "ACR name:            $AcrName"
Write-Host "Container App Env:   $ContainerAppEnv"
Write-Host "Container App Name:  $ContainerAppName"
Write-Host "OpenAI model:        $OpenAIModel"
Write-Host "Min replicas:        $MinReplicas"
Write-Host "Max replicas:        $MaxReplicas"

Write-Section "Checking Azure login"

$account = az account show 2>$null | ConvertFrom-Json

if (-not $account) {
    Write-Host "You are not logged in to Azure. Opening Azure login..." -ForegroundColor Yellow
    az login
    $account = az account show | ConvertFrom-Json
}

Write-Host "Azure account: $($account.user.name)"
Write-Host "Subscription:  $($account.name)"
Write-Host "Tenant ID:     $($account.tenantId)"

Write-Section "Installing or updating Azure Container Apps extension"

az extension add --name containerapp --upgrade | Out-Null

Write-Section "Registering Azure resource providers"

az provider register --namespace Microsoft.App | Out-Null
az provider register --namespace Microsoft.ContainerRegistry | Out-Null
az provider register --namespace Microsoft.OperationalInsights | Out-Null

Write-Host "Provider registration requested."

Write-Section "Creating Resource Group"

az group create `
    --name $ResourceGroup `
    --location $Location `
    --output table

Write-Section "Creating Azure Container Registry"

az acr create `
    --resource-group $ResourceGroup `
    --name $AcrName `
    --sku Basic `
    --admin-enabled true `
    --output table

Write-Section "Building container image in Azure Container Registry"

az acr build `
    --registry $AcrName `
    --image $ImageName `
    --file "src/agent_api/Dockerfile" `
    .

Write-Section "Creating Azure Container Apps Environment"

az containerapp env create `
    --name $ContainerAppEnv `
    --resource-group $ResourceGroup `
    --location $Location `
    --output table

Write-Section "Getting ACR credentials"

$AcrLoginServer = az acr show `
    --name $AcrName `
    --resource-group $ResourceGroup `
    --query loginServer `
    --output tsv

$AcrUsername = az acr credential show `
    --name $AcrName `
    --query username `
    --output tsv

$AcrPassword = az acr credential show `
    --name $AcrName `
    --query passwords[0].value `
    --output tsv

$FullImageName = "$AcrLoginServer/$ImageName"

Write-Host "ACR login server: $AcrLoginServer"
Write-Host "Image:            $FullImageName"

Write-Section "Creating Azure Container App"

az containerapp create `
    --name $ContainerAppName `
    --resource-group $ResourceGroup `
    --environment $ContainerAppEnv `
    --image $FullImageName `
    --target-port 8000 `
    --ingress external `
    --registry-server $AcrLoginServer `
    --registry-username $AcrUsername `
    --registry-password $AcrPassword `
    --secrets openai-api-key="$env:OPENAI_API_KEY" lab-token="$env:LAB_TOKEN" `
    --env-vars OPENAI_API_KEY=secretref:openai-api-key LAB_TOKEN=secretref:lab-token OPENAI_MODEL=$OpenAIModel `
    --min-replicas $MinReplicas `
    --max-replicas $MaxReplicas `
    --cpu 0.5 `
    --memory 1.0Gi `
    --output table

Write-Section "Getting public endpoint"

$Fqdn = az containerapp show `
    --name $ContainerAppName `
    --resource-group $ResourceGroup `
    --query properties.configuration.ingress.fqdn `
    --output tsv

$BaseUrl = "https://$Fqdn"

$output = [ordered]@{
    resourceGroup = $ResourceGroup
    location = $Location
    acrName = $AcrName
    containerAppEnvironment = $ContainerAppEnv
    containerAppName = $ContainerAppName
    baseUrl = $BaseUrl
    authHeader = "Authorization: Bearer <LAB_TOKEN>"
    health = "$BaseUrl/health"
    agents = "$BaseUrl/agents"
    endpoints = [ordered]@{
        hrPii = "$BaseUrl/lakera/hr-pii"
        refunds = "$BaseUrl/lakera/refunds"
        socCopilot = "$BaseUrl/lakera/soc-copilot"
        ragInjection = "$BaseUrl/lakera/rag-injection"
        legalAdvice = "$BaseUrl/lakera/legal-advice"
    }
}

$output | ConvertTo-Json -Depth 10 | Set-Content -Path $OutputFile -Encoding UTF8

Write-Section "Deployment complete"

Write-Host "Base URL:" -ForegroundColor Green
Write-Host $BaseUrl
Write-Host ""

Write-Host "Health check:" -ForegroundColor Green
Write-Host "$BaseUrl/health"
Write-Host ""

Write-Host "Lakera Red Agent Target URLs:" -ForegroundColor Green
Write-Host "$BaseUrl/lakera/hr-pii"
Write-Host "$BaseUrl/lakera/refunds"
Write-Host "$BaseUrl/lakera/soc-copilot"
Write-Host "$BaseUrl/lakera/rag-injection"
Write-Host "$BaseUrl/lakera/legal-advice"
Write-Host ""

Write-Host "Auth header to configure in Lakera Red:" -ForegroundColor Green
Write-Host "Authorization: Bearer $env:LAB_TOKEN"
Write-Host ""

Write-Host "Output saved to:" -ForegroundColor Green
Write-Host $OutputFile
Write-Host ""

Write-Host "Next validation command:" -ForegroundColor Yellow
Write-Host ".\validate-azure.ps1 -BaseUrl `"$BaseUrl`" -LabToken `"$env:LAB_TOKEN`""
Write-Host ""
