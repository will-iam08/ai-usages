# Package the existing three-meter lockup for Explorer without a third-party tool.
param([Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
$art = [uri](Resolve-Path "$PSScriptRoot\..\docs\images\app-icon-dark.png").Path
$frames = foreach ($px in 16,20,24,28,32,36,40,44,48,60,64,72,80,96,128,256) {
    $image = [Windows.Media.Imaging.BitmapImage]::new()
    $image.BeginInit()
    $image.UriSource = $art
    $image.DecodePixelWidth = $px
    $image.CacheOption = 'OnLoad'
    $image.EndInit()
    $png = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $stream = [IO.MemoryStream]::new()
    $png.Save($stream)
    [pscustomobject]@{ Size = $px; Data = $stream.ToArray() }
    $stream.Dispose()
}
$file = [IO.BinaryWriter]::new([IO.File]::Create($OutputPath))
try {
    $file.Write([uint16]0)
    $file.Write([uint16]1)
    $file.Write([uint16]$frames.Count)
    # ICONDIR then one 16-byte ICONDIRENTRY per PNG; 0 encodes 256 px.
    $offset = 6 + 16 * $frames.Count
    foreach ($frame in $frames) {
        $dim = [byte]($frame.Size % 256)
        $file.Write([byte[]]@($dim,$dim,0,0))
        $file.Write([uint16]1)
        $file.Write([uint16]32)
        $file.Write([uint32]$frame.Data.Length)
        $file.Write([uint32]$offset)
        $offset += $frame.Data.Length
    }
    foreach ($frame in $frames) { $file.Write($frame.Data) }
} finally { $file.Dispose() }

# Decode the actual ICO, including the 256-pixel Explorer frame.
$ico = [Windows.Media.Imaging.IconBitmapDecoder]::new([uri]$OutputPath, 'IgnoreImageCache', 'OnLoad')
if (($ico.Frames.PixelWidth -join ',') -ne ($frames.Size -join ',') -or
    ($ico.Frames.PixelHeight -join ',') -ne ($frames.Size -join ',')) {
    throw 'Missing or malformed AI Usages icon frame.'
}
Write-Output "PASS: AI Usages icon frames ($($frames.Size -join ', ') px)."
