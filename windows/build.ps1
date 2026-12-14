param([switch]$LiveCodex, [switch]$LiveHarness)
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) { throw 'Needs 64-bit Windows with .NET Framework 4.8.' }
$out = Join-Path $PSScriptRoot 'out'
$null = New-Item -ItemType Directory -Path $out -Force
Push-Location $PSScriptRoot
try {
    & $csc /nologo /optimize+ /platform:x64 /target:winexe /win32manifest:AIUsages.manifest "/out:$out\AI Usages.exe" /r:System.Web.Extensions.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Runtime.Serialization.dll /r:System.Xml.dll Quota.cs Codex.cs Harness.cs Glass.cs Tray.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /optimize+ /platform:x64 /target:exe "/out:$out\ClaudeQuotaBridge.exe" /r:System.Web.Extensions.dll Quota.cs ClaudeBridge.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /optimize+ /platform:x64 /target:exe "/out:$out\Probe.exe" /r:System.Web.Extensions.dll /r:System.Runtime.Serialization.dll /r:System.Xml.dll Quota.cs Codex.cs Harness.cs Probe.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\Probe.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    if ($LiveCodex) {
        & "$out\Probe.exe" --live-codex
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    if ($LiveHarness) {
        & "$out\Probe.exe" --live-harness
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    $smoke = Start-Process -FilePath "$out\AI Usages.exe" -ArgumentList '--smoke-test' -WindowStyle Hidden -Wait -PassThru
    if ($smoke.ExitCode) { exit $smoke.ExitCode }
    Write-Output 'PASS: Windows dashboard, tray, theme layouts, quota countdown, glass levels, and pin smoke test.'
} finally { Pop-Location }
