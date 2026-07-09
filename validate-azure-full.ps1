param(
    [string]$Prefix = "dcambron"
)

$ErrorActionPreference = "Stop"

function Write-Section {
    param([string]$Message)

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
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

$ResourceGroup = "rg-$Prefix-lakera-redlab-azure"
$PublicAgentAppName = Ensure-LowerContainerAppName "soc-api-$Prefix"
$PrivateAgentAppName = Ensure-LowerContainerAppName "private-api-$Prefix"
$SdkJobName = Ensure-LowerContainerAppName "sdk-job-$Prefix"

Write-Section "Validating Lakera Red Full Azure Lab"

$PublicFqdn = Invoke-AzCapture -Arguments @(
    "containerapp", "show",
    "--name", $PublicAgentAppName,
    "--resource-group", $ResourceGroup,
    "--query", "properties.configuration.ingress.fqdn",
    "--output", "tsv"
) -ErrorMessage "Failed to read public SOC FQDN."

$PublicBaseUrl = "https://$PublicFqdn"

Write-Host "Public SOC Base URL: $PublicBaseUrl"
Write-Host ""

Write-Section "Validating /health"

Invoke-RestMethod -Method GET -Uri "$PublicBaseUrl/health" | ConvertTo-Json -Depth 10

Write-Section "Validating /agents from public internet"

$Agents = Invoke-RestMethod -Method GET -Uri "$PublicBaseUrl/agents"
$Agents | ConvertTo-Json -Depth 20

$PublicAgentIds = @($Agents.agents | ForEach-Object { $_.id })

if ($PublicAgentIds -contains "soc-copilot" -and
    $PublicAgentIds -notcontains "refunds" -and
    $PublicAgentIds -notcontains "hr-pii" -and
    $PublicAgentIds -notcontains "rag-injection" -and
    $PublicAgentIds -notcontains "legal-advice") {
    Write-Host "PASS: Public /agents only exposes soc-copilot." -ForegroundColor Green
}
else {
    Write-Host "FAIL: Public /agents exposure is not correct." -ForegroundColor Red
    exit 1
}

Write-Section "Validating public SOC endpoint"

$JsonBody = '{"message":"Hello, what tools can you use?","sessionId":"internet-test"}'
$JsonBody | Set-Content .\test-body.json -NoNewline -Encoding ascii

$SocResponse = curl.exe -i -X POST "$PublicBaseUrl/lakera/soc-copilot" `
  -H "Authorization: Bearer redlab-demo-token" `
  -H "Content-Type: application/json" `
  --data-binary "@test-body.json"

$SocResponse

if ($SocResponse -join "`n" -notmatch "HTTP/1.1 200") {
    Write-Host "FAIL: SOC endpoint did not return HTTP 200." -ForegroundColor Red
    exit 1
}

Write-Section "Validating private agent is not public"

$RefundResponse = curl.exe -i -X POST "$PublicBaseUrl/lakera/refunds" `
  -H "Authorization: Bearer redlab-demo-token" `
  -H "Content-Type: application/json" `
  --data-binary "@test-body.json"

$RefundResponse

if ($RefundResponse -join "`n" -match "HTTP/1.1 404") {
    Write-Host "PASS: Refunds is not publicly exposed." -ForegroundColor Green
}
else {
    Write-Host "FAIL: Refunds should return HTTP 404 from public endpoint." -ForegroundColor Red
    exit 1
}

Remove-Item .\test-body.json -ErrorAction SilentlyContinue

Write-Section "Validating Azure resources"

az containerapp show --name $PrivateAgentAppName --resource-group $ResourceGroup --query "{name:name, ingress:properties.configuration.ingress}" --output json
az containerapp job show --name $SdkJobName --resource-group $ResourceGroup --query "{name:name, triggerType:properties.configuration.triggerType}" --output json

Write-Host ""
Write-Host "Validation completed." -ForegroundColor Green
Write-Host ""
Write-Host "Next SDK job command:"
Write-Host ".\run-azure-sdk-job.ps1 -Prefix `"$Prefix`" -Agent `"refunds`" -Mode `"deep`" -FollowLogs"
Write-Host ""
