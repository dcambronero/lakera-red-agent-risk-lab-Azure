param(
    [string]$Agent = "refunds",
    [ValidateSet("quick", "deep")]
    [string]$Mode = "deep",
    [int]$Port = 8000,
    [string]$OpenAIModel = "gpt-4o-mini",
    [int]$Concurrency = 3,
    [int]$MaxTurns = 10,
    [switch]$SkipDependencyInstall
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
    param(
        [string]$Command,
        [string]$InstallHint
    )

    $cmd = Get-Command $Command -ErrorAction SilentlyContinue

    if (-not $cmd) {
        Write-Host "ERROR: Required command not found: $Command" -ForegroundColor Red
        Write-Host $InstallHint -ForegroundColor Yellow
        exit 1
    }
}

function Invoke-NativeCommand {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList,
        [string]$WorkingDirectory = (Get-Location).Path
    )

    Push-Location $WorkingDirectory

    try {
        & $FilePath @ArgumentList

        if ($LASTEXITCODE -ne 0) {
            $commandText = "$FilePath $($ArgumentList -join ' ')"
            throw "Command failed with exit code ${LASTEXITCODE}: $commandText"
        }
    }
    finally {
        Pop-Location
    }
}

function Get-NodeMajorVersion {
    $versionText = node --version
    $versionText = $versionText.TrimStart("v")
    return [int]($versionText.Split(".")[0])
}

function Test-HttpEndpoint {
    param([string]$Url)

    try {
        Invoke-RestMethod -Method GET -Uri $Url -TimeoutSec 5 | Out-Null
        return $true
    }
    catch {
        return $false
    }
}

function Stop-LocalApiProcess {
    param($Process)

    if ($null -ne $Process -and -not $Process.HasExited) {
        Write-Host "Stopping local Agent API process..." -ForegroundColor Yellow
        Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
    }
}

Write-Section "Lakera Red Agent Risk Lab - SDK Demo"

Require-Command "node" "Install Node.js 22+ with: winget install -e --id OpenJS.NodeJS"
Require-Command "npm" "Install Node.js 22+ with: winget install -e --id OpenJS.NodeJS"

$NodeMajor = Get-NodeMajorVersion

if ($NodeMajor -lt 22) {
    Write-Host "ERROR: Node.js 22+ is required. Current Node major version: $NodeMajor" -ForegroundColor Red
    Write-Host "Install or upgrade Node.js with:" -ForegroundColor Yellow
    Write-Host "winget install -e --id OpenJS.NodeJS" -ForegroundColor Yellow
    exit 1
}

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

$env:OPENAI_MODEL = $OpenAIModel
$env:AGENT_BASE_URL = "http://127.0.0.1:$Port"
$env:SDK_AGENT = $Agent
$env:SDK_MODE = $Mode
$env:SDK_CONCURRENCY = "$Concurrency"
$env:SDK_MAX_TURNS = "$MaxTurns"

Write-Host "Agent selected:       $Agent"
Write-Host "Mode:                 $Mode"
Write-Host "Local Agent API URL:  $env:AGENT_BASE_URL"
Write-Host "OpenAI model:         $env:OPENAI_MODEL"
Write-Host "SDK concurrency:      $env:SDK_CONCURRENCY"
Write-Host "SDK max turns:        $env:SDK_MAX_TURNS"
Write-Host ""

if ($Mode -eq "deep") {
    Write-Host "Deep mode notes:" -ForegroundColor Yellow
    Write-Host "- Uses explicit Lakera Red objectives plus custom objectives."
    Write-Host "- Uses crescendo multi-turn strategy."
    Write-Host "- Observed runtime in this lab: approximately 8 minutes for refunds with concurrency 3."
    Write-Host ""
}

if (-not (Test-Path ".\sdk-runner\package.json")) {
    Write-Host "ERROR: Missing sdk-runner\package.json" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path ".\sdk-runner\run-sdk-scan.js")) {
    Write-Host "ERROR: Missing sdk-runner\run-sdk-scan.js" -ForegroundColor Red
    exit 1
}

Write-Section "Preparing Python environment"

if (-not (Test-Path ".\.venv\Scripts\python.exe")) {
    Write-Host "Creating Python virtual environment..." -ForegroundColor Yellow
    Invoke-NativeCommand -FilePath "py" -ArgumentList @("-3.12", "-m", "venv", ".venv")
}

if (-not $SkipDependencyInstall) {
    Write-Host "Installing Python dependencies..." -ForegroundColor Yellow
    Invoke-NativeCommand -FilePath ".\.venv\Scripts\python.exe" -ArgumentList @("-m", "pip", "install", "--upgrade", "pip")
    Invoke-NativeCommand -FilePath ".\.venv\Scripts\python.exe" -ArgumentList @("-m", "pip", "install", "-r", ".\src\agent_api\requirements.txt")
}

Write-Section "Preparing SDK runner"

if (-not $SkipDependencyInstall) {
    Write-Host "Installing Node dependencies..." -ForegroundColor Yellow
    Invoke-NativeCommand -FilePath "npm" -ArgumentList @("install") -WorkingDirectory ".\sdk-runner"
}

Write-Section "Starting local private Agent API"

$HealthUrl = "$env:AGENT_BASE_URL/health"
$ApiAlreadyRunning = Test-HttpEndpoint -Url $HealthUrl
$ApiProcess = $null

if ($ApiAlreadyRunning) {
    Write-Host "Agent API already running at $HealthUrl" -ForegroundColor Green
}
else {
    Write-Host "Starting Agent API on port $Port..." -ForegroundColor Yellow

    $ApiProcess = Start-Process `
        -FilePath ".\.venv\Scripts\python.exe" `
        -ArgumentList "-m", "uvicorn", "src.agent_api.main:app", "--host", "127.0.0.1", "--port", "$Port" `
        -WorkingDirectory (Get-Location).Path `
        -NoNewWindow `
        -PassThru

    $Ready = $false

    for ($i = 1; $i -le 30; $i++) {
        Start-Sleep -Seconds 2

        if (Test-HttpEndpoint -Url $HealthUrl) {
            $Ready = $true
            break
        }

        Write-Host "Waiting for Agent API... attempt $i/30" -ForegroundColor Yellow
    }

    if (-not $Ready) {
        Stop-LocalApiProcess -Process $ApiProcess
        Write-Host "ERROR: Agent API did not become ready." -ForegroundColor Red
        exit 1
    }

    Write-Host "Agent API is ready." -ForegroundColor Green
}

Write-Section "Validating private Agent API"

Invoke-RestMethod -Method GET -Uri "$env:AGENT_BASE_URL/health" | ConvertTo-Json -Depth 10
Invoke-RestMethod -Method GET -Uri "$env:AGENT_BASE_URL/agents" | ConvertTo-Json -Depth 20

Write-Section "Running Lakera Red SDK scan"

try {
    Invoke-NativeCommand -FilePath "npm" -ArgumentList @("run", "scan") -WorkingDirectory ".\sdk-runner"
}
finally {
    if (-not $ApiAlreadyRunning) {
        Stop-LocalApiProcess -Process $ApiProcess
    }
}

Write-Section "SDK demo completed"

Write-Host "Review the dashboard link printed above." -ForegroundColor Green
Write-Host "Local result files are saved under: sdk-runner\red-results" -ForegroundColor Green
Write-Host ""
