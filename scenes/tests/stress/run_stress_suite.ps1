# Own Hands — run combat stress auto-suite (editor binary, not exported).
# CSV → %APPDATA%\Godot\app_userdata\<project>\stress_results\
$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = Resolve-Path (Join-Path $PSScriptRoot "..\..\..")
$Scene = "res://scenes/tests/stress/stress_test.tscn"

Write-Host "Project: $Project"
Write-Host "Scene:   $Scene"
& $Godot --path $Project $Scene -- --auto-suite
Write-Host "EXIT $LASTEXITCODE"

$ud = Join-Path $env:APPDATA "Godot\app_userdata\own-hands-gd\stress_results"
$copyTo = Join-Path $Project "build\stress_results"
New-Item -ItemType Directory -Force -Path $copyTo | Out-Null
$latest = Get-ChildItem $ud -Filter "stress_*.csv" -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending |
  Select-Object -First 1
if ($latest) {
  Copy-Item $latest.FullName $copyTo -Force
  Write-Host "Copied → $(Join-Path $copyTo $latest.Name)"
}
Get-ChildItem $ud -Filter "stress_*.csv" -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending |
  Select-Object -First 5 FullName, LastWriteTime, Length
