# HDD Cloner - loads the cloner (HddCloner.cs, kept next to this script) and opens its window.
# Extra arguments are passed straight through, e.g. --selftest <png>, --testcopy, --testbad.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
try {
    if (-not ('Program' -as [type])) {
        $code = [IO.File]::ReadAllText((Join-Path $here 'HddCloner.cs')) -replace '(?m)^\[assembly:.*$', ''
        Add-Type -TypeDefinition $code -ReferencedAssemblies System.Management, System.Windows.Forms, System.Drawing, System.Core
    }
    $ico = Join-Path $here 'HddCloner.ico'
    [string[]]$argv = @('--icon', $ico) + @($args | ForEach-Object { [string]$_ })
    exit [Program]::Main($argv)
}
catch {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show("HDD Cloner could not start:`n`n$($_.Exception.Message)", 'HDD Cloner', 'OK', 'Error') | Out-Null
    exit 1
}
