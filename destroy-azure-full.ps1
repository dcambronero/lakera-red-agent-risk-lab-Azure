param(
    [string]$Prefix = "dcambron"
)

$ErrorActionPreference = "Stop"

$ResourceGroup = "rg-$Prefix-lakera-redlab-azure"

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Lakera Red Agent Risk Lab - Full Azure Destroy" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

Write-Host "This will delete the full Azure lab Resource Group:" -ForegroundColor Yellow
Write-Host $ResourceGroup -ForegroundColor Yellow
Write-Host ""

Write-Host "Resources that will be deleted:" -ForegroundColor Yellow
Write-Host "- Azure Container Apps Environment"
Write-Host "- Public SOC Agent API"
Write-Host "- Private Agent API"
Write-Host "- Lakera Red SDK Job"
Write-Host "- Azure Container Registry"
Write-Host "- Log Analytics resources created inside the Resource Group"
Write-Host "- Any other resource inside this Resource Group"
Write-Host ""

Write-Host "Current Azure account:" -ForegroundColor Cyan
az account show --query "{name:name, id:id, tenantId:tenantId, user:user.name}" --output table

Write-Host ""
Write-Host "Type DELETE to continue:" -ForegroundColor Red

$Confirmation = Read-Host

if ($Confirmation -ne "DELETE") {
    Write-Host ""
    Write-Host "Cancelled. No Azure resources were deleted." -ForegroundColor Yellow
    Write-Host ""
    exit 0
}

Write-Host ""
Write-Host "Deleting Resource Group: $ResourceGroup" -ForegroundColor Yellow
Write-Host ""

az group delete `
  --name $ResourceGroup `
  --yes `
  --no-wait

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "ERROR: Azure Resource Group deletion command failed." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Delete operation started successfully." -ForegroundColor Green
Write-Host "Azure may take several minutes to remove all resources." -ForegroundColor Green
Write-Host ""

Write-Host "To check deletion status:" -ForegroundColor Cyan
Write-Host "az group exists --name $ResourceGroup"
Write-Host ""

Write-Host "Expected result after deletion completes:"
Write-Host "false"
Write-Host ""
