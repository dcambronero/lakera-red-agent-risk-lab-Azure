param(
    [string]$Prefix = "redlab"
)

$ErrorActionPreference = "Stop"

function Normalize-For-AzureName {
    param(
        [string]$Value,
        [int]$MaxLength = 24
    )

    $normalized = $Value.ToLower()
    $normalized = $normalized -replace '[^a-z0-9-]', '-'
    $normalized = $normalized -replace '-+', '-'
    $normalized = $normalized.Trim('-')

    if ([string]::IsNullOrWhiteSpace($normalized)) {
        $normalized = "redlab"
    }

    if ($normalized.Length -gt $MaxLength) {
        $normalized = $normalized.Substring(0, $MaxLength)
    }

    return $normalized
}

$SafePrefix = Normalize-For-AzureName -Value $Prefix -MaxLength 14
$ResourceGroup = "rg-$SafePrefix-lakera-redlab"

Write-Host ""
Write-Host "This will delete the Azure Resource Group:" -ForegroundColor Yellow
Write-Host $ResourceGroup -ForegroundColor Red
Write-Host ""

$confirmation = Read-Host "Type DELETE to continue"

if ($confirmation -ne "DELETE") {
    Write-Host "Cancelled." -ForegroundColor Yellow
    exit 0
}

az group delete `
    --name $ResourceGroup `
    --yes `
    --no-wait

Write-Host ""
Write-Host "Delete requested for resource group: $ResourceGroup" -ForegroundColor Green
Write-Host ""
