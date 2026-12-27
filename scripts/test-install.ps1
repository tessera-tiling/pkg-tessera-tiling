$ErrorActionPreference = 'Stop'
# Run the shipped script with simulated Windows APIs, never a real MSI.
$source = Get-Content -Raw "$PSScriptRoot/../web/install.ps1"
$source = $source.Replace('[Environment]::OSVersion.Version.Build', '22631')
$installer = [scriptblock]::Create($source)
$env:OS = 'Windows_NT'
function Get-ItemProperty { @{PROCESSOR_ARCHITECTURE=$cpu} }
function Invoke-RestMethod {
    @{tag='1.0.0-beta.5';assets=@{
        'tessera-1.0.0-beta.5-windows-x86_64.msi'=('sha256:' + 'a'*64)
        'tessera-1.0.0-beta.5-windows-aarch64.msi'=('sha256:' + 'b'*64)
    }}
}
function Read-Host { $answer }
function Invoke-WebRequest {
    param([switch]$UseBasicParsing, $Uri, $OutFile)
    if ($Uri -ne "https://github.com/tessera-tiling/tessera-tiling/releases/download/1.0.0-beta.5/tessera-1.0.0-beta.5-windows-$expected.msi") { throw "Wrong MSI: $Uri" }
    $script:downloads++
}
function Get-FileHash { @{Hash=$hash} }
function Start-Process { $script:started++; @{ExitCode=0} }
$downloads = $started = 0
$cpu = 'AMD64'
$expected = 'x86_64'
$hash = 'a'*64
$answer = 'n'
& $installer
$answer = 'yes'
& $installer -DryRun
if ($downloads) { throw 'Unexpected download' }
& $installer
$cpu = 'ARM64'
$expected = 'aarch64'
try { & $installer; throw 'Accepted bad hash' }
catch { if ($_.Exception.Message -notlike 'SHA-256 mismatch*') { throw } }
$hash = 'b'*64
& $installer
if ($downloads -ne 3 -or $started -ne 2) { throw 'Unexpected MSI invocation count' }
Write-Host 'Windows installer tests passed'
