param([switch]$LiveCodex, [switch]$LiveHarness)
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) { throw 'Needs 64-bit Windows with .NET Framework 4.8.' }
$out = Join-Path $PSScriptRoot 'out'
$null = New-Item -ItemType Directory -Path $out -Force
$framework = Split-Path -Parent $csc
$wpf = Join-Path $framework 'WPF'
$wpfRefs = @("/r:$wpf\WindowsBase.dll","/r:$wpf\PresentationCore.dll","/r:$wpf\PresentationFramework.dll","/r:$framework\System.Xaml.dll")
Push-Location $PSScriptRoot
try {
    & "$PSScriptRoot\PackIcon.ps1" "$out\AIUsages.ico"
    # Reuse the monochrome marks from the Mac asset catalog.
    $brands = foreach ($id in 'Codex','Claude','Antigravity','Devin') {
        $svg = "..\AIUsage\Assets.xcassets\Provider$id.imageset\provider-$($id.ToLowerInvariant()).svg"
        "/resource:$svg,brand.$id"
    }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:winexe $brands /win32manifest:AIUsages.manifest "/win32icon:$out\AIUsages.ico" /main:AIUsages.Windows.FloatingProgram $wpfRefs "/out:$out\AI Usages.exe" /r:System.Web.Extensions.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Runtime.Serialization.dll /r:System.Xml.dll Quota.cs Codex.cs Harness.cs Glass.cs Tray.cs Antigravity.cs FloatingDashboard.cs PanelMaterial.cs ToolInventory.cs MemoryPanel.cs PanelMotion.cs Hermes.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:exe "/out:$out\ClaudeQuotaBridge.exe" /r:System.Web.Extensions.dll Quota.cs ClaudeBridge.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:exe "/out:$out\Probe.exe" /r:System.Web.Extensions.dll /r:System.Runtime.Serialization.dll /r:System.Xml.dll Quota.cs Codex.cs Harness.cs Probe.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\Probe.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:exe "/out:$out\HermesProbe.exe" ToolInventory.cs Hermes.cs HermesProbe.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\HermesProbe.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    if ($LiveCodex) {
        & "$out\Probe.exe" --live-codex
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    if ($LiveHarness) {
        & "$out\Probe.exe" --live-harness
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:exe "/out:$out\AntigravityProbe.exe" /r:System.Web.Extensions.dll Quota.cs Antigravity.cs AntigravityProbe.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\AntigravityProbe.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $csc /nologo /codepage:65001 /optimize+ /platform:x64 /target:exe /main:AIUsages.Windows.BulkRegressionProbe $wpfRefs "/out:$out\BulkRegressionProbe.exe" /r:System.Web.Extensions.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Runtime.Serialization.dll /r:System.Xml.dll Quota.cs Codex.cs Harness.cs Glass.cs Tray.cs Antigravity.cs ToolInventory.cs MemoryPanel.cs BulkRegressionProbe.cs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\BulkRegressionProbe.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & "$out\BulkRegressionProbe.exe" --mutations
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    $classic = Start-Process -FilePath "$out\AI Usages.exe" -ArgumentList '--classic-smoke-test' -WindowStyle Hidden -Wait -PassThru
    if ($classic.ExitCode) { exit $classic.ExitCode }
    $smoke = Start-Process -FilePath "$out\AI Usages.exe" -ArgumentList '--smoke-test' -WindowStyle Hidden -Wait -PassThru
    if ($smoke.ExitCode) { exit $smoke.ExitCode }
    Write-Output 'PASS: floating translucent dashboard and classic Windows regressions, including embedded window and tray icons.'
} finally { Pop-Location }
