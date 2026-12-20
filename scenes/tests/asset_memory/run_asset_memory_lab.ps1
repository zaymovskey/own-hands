$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
Write-Host "=== CPU/disk lab (headless) ==="
& $Godot --headless --path $Project -s "res://scenes/tests/asset_memory/asset_memory_lab.gd"
Write-Host "CPU_EXIT $LASTEXITCODE"
Write-Host "=== VRAM pass (windowed) ==="
& $Godot --path $Project "res://scenes/tests/asset_memory/asset_memory_vram.tscn"
Write-Host "VRAM_EXIT $LASTEXITCODE"
$report = Join-Path $Project "build\asset_memory_lab\ASSET_MEMORY_REPORT.md"
Write-Host "REPORT: $report"
if (Test-Path $report) { Get-Item $report | Select-Object FullName, Length, LastWriteTime }
