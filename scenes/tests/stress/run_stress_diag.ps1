# Isolation diag: A/B/C × legacy/optimized × 25/50/100 × 1/5/8 layers (wall-clock metrics).
$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$Scene = "res://scenes/tests/stress/stress_test.tscn"
Write-Host "DIAG suite (≈6–8 min)…"
& $Godot --path $Project $Scene -- --diag-suite
Write-Host "EXIT $LASTEXITCODE"
$build = Join-Path $Project "build\stress_results"
Get-ChildItem $build -Filter "stress_diag_*" -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending |
  Select-Object -First 6 Name, Length, LastWriteTime
