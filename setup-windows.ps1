param(
    [string]$InstallPath = "C:\CalendarSync",
    [string]$Configuration = "Release",
    [string]$ServiceName = "CalendarExporter",
    [switch]$InstallService,
    [switch]$StartService
)

$ErrorActionPreference = "Stop"

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-ConfigLooksReady {
    param([string]$ConfigPath)

    if (-not (Test-Path $ConfigPath)) {
        return $false
    }

    $content = Get-Content -Raw -Path $ConfigPath
    return $content -notmatch "your-calendar-sync-bucket"
}

$repoRoot = $PSScriptRoot
$projectPath = Join-Path $repoRoot "WindowsExporter\CalendarExporter.csproj"
$sourceConfigPath = Join-Path $repoRoot "WindowsExporter\appsettings.json"
$installedConfigPath = Join-Path $InstallPath "appsettings.json"
$exePath = Join-Path $InstallPath "CalendarExporter.exe"

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw ".NET 8 SDK is required. Install it, then rerun this script."
}

if (-not (Test-Path $projectPath)) {
    throw "Could not find Windows exporter project at $projectPath"
}

Write-Host "Restoring Windows exporter..."
dotnet restore $projectPath

Write-Host "Publishing Windows exporter to $InstallPath..."
dotnet publish $projectPath -c $Configuration -o $InstallPath --self-contained false

if (-not (Test-Path $installedConfigPath)) {
    Write-Host "Creating appsettings.json from template..."
    Copy-Item -Path $sourceConfigPath -Destination $installedConfigPath
} else {
    Write-Host "Keeping existing appsettings.json at $installedConfigPath"
}

if ($InstallService) {
    if (-not (Test-IsAdministrator)) {
        throw "Run PowerShell as Administrator to install the Windows service."
    }

    if (-not (Test-Path $exePath)) {
        throw "Published executable was not found at $exePath"
    }

    $existingService = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue

    if ($existingService) {
        if ($existingService.Status -eq "Running") {
            Write-Host "Stopping existing $ServiceName service..."
            Stop-Service -Name $ServiceName -Force
            $existingService.WaitForStatus("Stopped", "00:00:30")
        }

        Write-Host "Updating existing $ServiceName service..."
        & sc.exe config $ServiceName binPath= "`"$exePath`"" start= auto | Out-Null
    } else {
        Write-Host "Creating $ServiceName service..."
        & sc.exe create $ServiceName binPath= "`"$exePath`"" start= auto | Out-Null
    }

    if ($StartService) {
        if (-not (Test-ConfigLooksReady -ConfigPath $installedConfigPath)) {
            throw "Edit $installedConfigPath before starting the service."
        }

        Write-Host "Starting $ServiceName service..."
        Start-Service -Name $ServiceName
    } else {
        Write-Host "Service installed. Start it later with: Start-Service -Name $ServiceName"
    }
} else {
    Write-Host "Build and install complete. To install the service, rerun with -InstallService as Administrator."
}

Write-Host "Config file: $installedConfigPath"
