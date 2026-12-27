# Tessera for Windows 11. Run a saved copy with -DryRun to preview.
param([switch]$DryRun)
& {
    $ErrorActionPreference = 'Stop'
    Write-Host "`n  Tessera  /  Windows installer" -ForegroundColor Cyan
    if ($env:OS -ne 'Windows_NT' -or [Environment]::OSVersion.Version.Build -lt 22000) {
        throw 'Tessera requires Windows 11.'
    }
    $cpu = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
    $arch = switch ($cpu) {
        'AMD64' { 'x86_64' }
        'ARM64' { 'aarch64' }
        default { throw "Unsupported processor: $cpu" }
    }
    $release = Invoke-RestMethod 'https://pkg.tesseratiling.app/windows.json'
    $tag = [string]$release.tag
    if ($tag -cnotmatch '^v?[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.-]+)?$') { throw 'Invalid release version.' }
    $name = "tessera-$($tag.TrimStart('v'))-windows-$arch.msi"
    $digest = [string]$release.assets.$name
    if ($digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "No verified MSI available for $cpu." }
    Write-Host "  Release    $tag`n  Package    $name`n"
    if ($DryRun -or (Read-Host 'Download and open the installer? [y/N]') -notin 'y','yes') { return }
    $dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $dir | Out-Null
    try {
        $file = Join-Path $dir $name
        Write-Host '  Downloading MSI...' -ForegroundColor Cyan
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/tessera-tiling/tessera-tiling/releases/download/$tag/$name" -OutFile $file
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $digest.Substring(7)) {
            throw 'SHA-256 mismatch. Installation stopped.'
        }
        Write-Host '  SHA-256 verified. Opening Windows Installer...' -ForegroundColor Green
        $result = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList "/i `"$file`"" -Wait -PassThru
        switch ($result.ExitCode) {
            0 { Write-Host '  Tessera installed.' -ForegroundColor Green }
            1602 { Write-Host '  Installation cancelled.' }
            3010 { Write-Host '  Installed. Restart Windows to finish.' }
            default { throw "Windows Installer returned $($result.ExitCode)." }
        }
    } finally {
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}
