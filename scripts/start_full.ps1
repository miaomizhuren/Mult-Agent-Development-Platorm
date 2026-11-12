param(
    [ValidateRange(1, 65535)]
    [int]$BackendPort = 8000,
    [ValidateRange(1, 65535)]
    [int]$FrontendPort = 3000,
    [switch]$SkipSeed
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$backendDirectory = Join-Path $projectRoot "backend"
$frontendDirectory = Join-Path $projectRoot "frontend"
$pythonPath = Join-Path $backendDirectory ".venv\Scripts\python.exe"
$npmPath = "C:\Program Files\nodejs\npm.cmd"
$dockerDirectory = "C:\Program Files\Docker\Docker\resources\bin"
$dockerPath = Join-Path $dockerDirectory "docker.exe"
$dataDirectory = Join-Path $projectRoot ".data"
$backendOutputLog = Join-Path $dataDirectory "multagent-full-backend.out.log"
$backendErrorLog = Join-Path $dataDirectory "multagent-full-backend.err.log"
$frontendOutputLog = Join-Path $dataDirectory "multagent-full-frontend.out.log"
$frontendErrorLog = Join-Path $dataDirectory "multagent-full-frontend.err.log"
$nextAppDataDirectory = Join-Path $dataDirectory "next-appdata"
$nextLocalAppDataDirectory = Join-Path $dataDirectory "next-localappdata"

function Clear-InvalidProxyEnvironment {
    foreach ($name in @("ALL_PROXY", "all_proxy", "HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy")) {
        Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
    }
}

function Wait-HttpReady {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][int]$Attempts,
        [Parameter(Mandatory = $true)][string]$ServiceName,
        [System.Diagnostics.Process]$Process
    )
    for ($attempt = 0; $attempt -lt $Attempts; $attempt += 1) {
        if ($Process -and $Process.HasExited) {
            throw "$ServiceName process exited before it became ready."
        }
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $Uri -TimeoutSec 2 | Out-Null
            return
        }
        catch {
            Start-Sleep -Milliseconds 500
        }
    }
    throw "$ServiceName did not become ready in time."
}

if (-not (Test-Path -LiteralPath $pythonPath -PathType Leaf)) {
    throw "backend/.venv was not found. Install the Python dependencies first."
}
if (-not (Test-Path -LiteralPath (Join-Path $frontendDirectory "node_modules") -PathType Container)) {
    throw "frontend/node_modules was not found. Install the frontend dependencies first."
}
if (-not (Test-Path -LiteralPath $npmPath -PathType Leaf)) {
    throw "Node.js/npm was not found."
}
if (-not (Test-Path -LiteralPath $dockerPath -PathType Leaf)) {
    throw "Docker Desktop was not found."
}
if (-not (Test-Path -LiteralPath (Join-Path $projectRoot ".env") -PathType Leaf)) {
    throw "The project root .env file was not found."
}

New-Item -ItemType Directory -Path $dataDirectory, $nextAppDataDirectory, $nextLocalAppDataDirectory -Force | Out-Null
Clear-InvalidProxyEnvironment
$env:PATH = "$dockerDirectory;$env:PATH"

# Reuse the GitHub CLI credential without writing the token to this script or
# the project .env file. Process environment variables override dotenv values.
$ghCommand = Get-Command "gh.exe" -ErrorAction SilentlyContinue
if ($ghCommand) {
    $githubToken = (& $ghCommand.Source auth token 2>$null)
    if ($LASTEXITCODE -eq 0 -and $githubToken) {
        $env:GITHUB_TOKEN = $githubToken.Trim()
    }
}

Push-Location $projectRoot
try {
    & $dockerPath compose up -d postgres etcd minio milvus
    if ($LASTEXITCODE -ne 0) {
        throw "The Docker infrastructure services failed to start."
    }
}
finally {
    Pop-Location
}

$postgresReady = $false
for ($attempt = 0; $attempt -lt 60; $attempt += 1) {
    if (Test-NetConnection -ComputerName 127.0.0.1 -Port 5432 -InformationLevel Quiet -WarningAction SilentlyContinue) {
        $postgresReady = $true
        break
    }
    Start-Sleep -Milliseconds 500
}
if (-not $postgresReady) {
    throw "PostgreSQL did not become ready within 30 seconds."
}

$backendProcess = $null
try {
    Invoke-RestMethod -Uri "http://127.0.0.1:$BackendPort/health" -TimeoutSec 2 | Out-Null
}
catch {
    $env:PYTHONPATH = $backendDirectory
    $backendProcess = Start-Process `
        -FilePath $pythonPath `
        -ArgumentList @("-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", "$BackendPort") `
        -WorkingDirectory $backendDirectory `
        -RedirectStandardOutput $backendOutputLog `
        -RedirectStandardError $backendErrorLog `
        -WindowStyle Hidden `
        -PassThru
    Wait-HttpReady -Uri "http://127.0.0.1:$BackendPort/health" -Attempts 120 -ServiceName "Backend" -Process $backendProcess
}

if (-not $SkipSeed) {
    $env:PYTHONPATH = $backendDirectory
    Push-Location $backendDirectory
    try {
        & $pythonPath (Join-Path $projectRoot "scripts\seed_demo_data.py")
        if ($LASTEXITCODE -ne 0) {
            throw "Demo data initialization failed."
        }
    }
    finally {
        Pop-Location
    }
}

$frontendProcess = $null
try {
    Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$FrontendPort" -TimeoutSec 2 | Out-Null
}
catch {
    $env:APPDATA = $nextAppDataDirectory
    $env:LOCALAPPDATA = $nextLocalAppDataDirectory
    $env:NEXT_TELEMETRY_DISABLED = "1"
    $env:NEXT_PUBLIC_API_BASE_URL = "http://127.0.0.1:$BackendPort"
    $frontendProcess = Start-Process `
        -FilePath $npmPath `
        -ArgumentList @("run", "dev", "--", "-p", "$FrontendPort") `
        -WorkingDirectory $frontendDirectory `
        -RedirectStandardOutput $frontendOutputLog `
        -RedirectStandardError $frontendErrorLog `
        -WindowStyle Hidden `
        -PassThru
    Wait-HttpReady -Uri "http://127.0.0.1:$FrontendPort" -Attempts 180 -ServiceName "Frontend" -Process $frontendProcess
}

Write-Host "Mult-Agent Development Platorm full mode is running:"
Write-Host "  Frontend: http://127.0.0.1:$FrontendPort"
Write-Host "  Backend: http://127.0.0.1:$BackendPort"
Write-Host "  API docs: http://127.0.0.1:$BackendPort/docs"
Write-Host "  Docker: PostgreSQL, etcd, MinIO, Milvus"
if ($backendProcess) { Write-Host "  Backend PID: $($backendProcess.Id)" }
if ($frontendProcess) { Write-Host "  Frontend PID: $($frontendProcess.Id)" }
