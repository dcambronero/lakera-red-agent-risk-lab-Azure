param(
    [string]$Prefix = "dcambronv4",
    [switch]$PublicOnly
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

    return (($output | Out-String).Trim())
}

$ResourceGroup = "rg-$Prefix-lakera-redlab-azure"
$PublicApp = "soc-api-$Prefix"
$PrivateApp = "private-api-$Prefix"
$Timestamp = Get-Date -Format "yyyyMMddHHmmss"
$AgentImageName = "agent-api:$Timestamp"

Write-Section "Updating Agent API image"

Write-Host "Prefix:         $Prefix"
Write-Host "Resource Group: $ResourceGroup"
Write-Host "Public App:     $PublicApp"
Write-Host "Private App:    $PrivateApp"
Write-Host "Public Only:    $PublicOnly"
Write-Host ""

Write-Section "Checking Azure resources"

Invoke-Az -Arguments @(
    "group", "show",
    "--name", $ResourceGroup
) -ErrorMessage "Resource Group not found."

Invoke-Az -Arguments @(
    "containerapp", "show",
    "--name", $PublicApp,
    "--resource-group", $ResourceGroup
) -ErrorMessage "Public SOC Container App not found."

if (-not $PublicOnly) {
    Invoke-Az -Arguments @(
        "containerapp", "show",
        "--name", $PrivateApp,
        "--resource-group", $ResourceGroup
    ) -ErrorMessage "Private Agent Container App not found."
}

$AcrName = Invoke-AzCapture -Arguments @(
    "acr", "list",
    "--resource-group", $ResourceGroup,
    "--query", "[0].name",
    "--output", "tsv"
) -ErrorMessage "Failed to find ACR."

if ([string]::IsNullOrWhiteSpace($AcrName)) {
    throw "No Azure Container Registry found in $ResourceGroup."
}

$AcrLoginServer = Invoke-AzCapture -Arguments @(
    "acr", "show",
    "--name", $AcrName,
    "--resource-group", $ResourceGroup,
    "--query", "loginServer",
    "--output", "tsv"
) -ErrorMessage "Failed to get ACR login server."

$AgentImage = "$AcrLoginServer/$AgentImageName"

Write-Host "ACR:        $AcrName"
Write-Host "Image:      $AgentImage"
Write-Host ""

Write-Section "Building new Agent API image"

Invoke-Az -Arguments @(
    "acr", "build",
    "--registry", $AcrName,
    "--resource-group", $ResourceGroup,
    "--image", $AgentImageName,
    "--file", ".\src\agent_api\Dockerfile",
    "."
) -ErrorMessage "Agent API image build failed."

Write-Section "Updating Public SOC Agent API"

Invoke-Az -Arguments @(
    "containerapp", "update",
    "--name", $PublicApp,
    "--resource-group", $ResourceGroup,
    "--image", $AgentImage,
    "--set-env-vars",
        "PUBLIC_AGENT_IDS=soc-copilot",
        "ALLOW_PRIVATE_AGENTS_OVER_NETWORK=false",
        "TOKEN_FORCE_RESTART=$Timestamp"
) -ErrorMessage "Failed to update Public SOC Agent API."

if (-not $PublicOnly) {
    Write-Section "Updating Private Agent API"

    Invoke-Az -Arguments @(
        "containerapp", "update",
        "--name", $PrivateApp,
        "--resource-group", $ResourceGroup,
        "--image", $AgentImage,
        "--set-env-vars",
            "PUBLIC_AGENT_IDS=none",
            "ALLOW_PRIVATE_AGENTS_OVER_NETWORK=true",
            "TOKEN_FORCE_RESTART=$Timestamp"
    ) -ErrorMessage "Failed to update Private Agent API."
}

Write-Section "Reading public endpoint"

$PublicFqdn = Invoke-AzCapture -Arguments @(
    "containerapp", "show",
    "--name", $PublicApp,
    "--resource-group", $ResourceGroup,
    "--query", "properties.configuration.ingress.fqdn",
    "--output", "tsv"
) -ErrorMessage "Failed to read public FQDN."

$PublicEndpoint = "https://$PublicFqdn/lakera/soc-copilot"

Write-Host ""
Write-Host "Agent API update completed." -ForegroundColor Green
Write-Host ""
Write-Host "Public SOC endpoint:"
Write-Host $PublicEndpoint -ForegroundColor Green
Write-Host ""
Write-Host "Now test Lakera Red Portal target connection again."
Write-Host ""
