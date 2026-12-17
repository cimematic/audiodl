$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$bin = Join-Path $root "resources\bin"
New-Item -ItemType Directory -Force -Path $bin | Out-Null

Write-Host "Downloading yt-dlp.exe..."
curl.exe -fsSL --retry 3 --retry-delay 3 --connect-timeout 20 --max-time 900 `
  -o (Join-Path $bin "yt-dlp.exe") `
  "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
if ($LASTEXITCODE -ne 0) { throw "yt-dlp download failed" }

Write-Host "Downloading ffmpeg (BtbN win64 GPL build)..."
$ffmpegZip = Join-Path $env:TEMP "audiodl-ffmpeg.zip"
$ffmpegDir = Join-Path $env:TEMP "audiodl-ffmpeg"
curl.exe -fsSL --retry 3 --retry-delay 3 --connect-timeout 20 --max-time 900 `
  -o $ffmpegZip `
  "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip"
if ($LASTEXITCODE -ne 0) { throw "ffmpeg download failed" }

if (Test-Path $ffmpegDir) { Remove-Item -Recurse -Force $ffmpegDir }
Expand-Archive -Path $ffmpegZip -DestinationPath $ffmpegDir -Force

$ffmpeg = Get-ChildItem -Path $ffmpegDir -Recurse -Filter "ffmpeg.exe" | Select-Object -First 1
$ffprobe = Get-ChildItem -Path $ffmpegDir -Recurse -Filter "ffprobe.exe" | Select-Object -First 1
if (-not $ffmpeg -or -not $ffprobe) { throw "ffmpeg.exe / ffprobe.exe not found in archive" }

Copy-Item $ffmpeg.FullName (Join-Path $bin "ffmpeg.exe") -Force
Copy-Item $ffprobe.FullName (Join-Path $bin "ffprobe.exe") -Force

Get-ChildItem $bin | Format-Table Name, Length
