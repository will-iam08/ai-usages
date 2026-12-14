# Run separately in a Windows desktop session: powershell.exe -NoProfile -File .\windows\test-motion.ps1
$ErrorActionPreference = 'Stop'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$wpf = Join-Path $framework 'WPF'
$out = Join-Path $PSScriptRoot 'out'
$null = New-Item -Path $out -ItemType Directory -Force
& "$framework\csc.exe" /nologo /platform:x64 /target:exe /define:MOTION_PROBE "/out:$out\MotionProbe.exe" `
    "/r:$wpf\WindowsBase.dll" "/r:$wpf\PresentationCore.dll" "/r:$wpf\PresentationFramework.dll" `
    "/r:$framework\System.Xaml.dll" "$PSScriptRoot\PanelMotion.cs" "$PSScriptRoot\MotionProbe.cs"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& "$out\MotionProbe.exe"
exit $LASTEXITCODE
