# Build the Windows exes and the Linux package into dist\.
# Needs Windows (the C# compiler that ships with .NET Framework 4.x) and Python 3 for the Linux package.
# Each exe is a small launcher with the app's PowerShell script (and icon) embedded;
# it unpacks them to %LOCALAPPDATA% and runs them with Windows PowerShell.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) { throw ".NET Framework 4 C# compiler not found at $csc" }
$dist = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

$apps = @(
    @{ Dir = 'drive-formatter'; Exe = 'Drive Formatter.exe'; Ico = 'DriveFormatter.ico'; Res = @('DriveFormatter.ps1', 'DriveFormatter.ico') },
    @{ Dir = 'hdd-cloner';      Exe = 'HDD Cloner.exe';      Ico = 'HddCloner.ico';      Res = @('HddCloner.ps1', 'HddCloner.cs', 'HddCloner.ico') },
    @{ Dir = 'robocopy-gui';    Exe = 'RoboCopy GUI.exe';    Ico = 'RoboCopy-GUI.ico';   Res = @('RoboCopy-GUI.ps1', 'RoboCopy-GUI.ico') }
)
foreach ($a in $apps) {
    $src = Join-Path $PSScriptRoot "windows\$($a.Dir)"
    $cargs = @('/nologo', '/optimize+', '/target:winexe', '/platform:anycpu',
        "/out:$(Join-Path $dist $a.Exe)",
        "/win32icon:$(Join-Path $src $a.Ico)",
        "/win32manifest:$(Join-Path $src 'app.manifest')",
        '/reference:System.Windows.Forms.dll')
    foreach ($r in $a.Res) { $cargs += "/resource:$(Join-Path $src $r),$r" }
    $cargs += (Join-Path $src 'Launcher.cs')
    & $csc @cargs
    if ($LASTEXITCODE) { throw "Build failed: $($a.Exe)" }
    Write-Host "Built dist\$($a.Exe)"
}

# Linux: MyApps-Linux.tar.gz with a top-level MyApps-Linux folder (keeps the execute bits)
py -3 (Join-Path $PSScriptRoot 'make_linux_tar.py') (Join-Path $PSScriptRoot 'linux') (Join-Path $dist 'MyApps-Linux.tar.gz')
if ($LASTEXITCODE) { throw "Linux package failed" }
Write-Host "Built dist\MyApps-Linux.tar.gz"
