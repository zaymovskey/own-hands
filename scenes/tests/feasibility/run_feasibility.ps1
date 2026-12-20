$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$Lab = Join-Path $Project "build\feasibility_lab"

Write-Host "=== 1) BAKE full library (crop+dedupe+pack) ==="
& $Godot --headless --path $Project -s "res://scenes/tests/feasibility/feasibility_bake.gd"
Write-Host "BAKE_EXIT $LASTEXITCODE"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2) RUNTIME suite 50/100 x 5/8 ==="
& $Godot --path $Project "res://scenes/tests/feasibility/feasibility_test.tscn" -- --feasibility-suite
Write-Host "RUNTIME_EXIT $LASTEXITCODE"

Write-Host "REPORT: $(Join-Path $Lab 'FEASIBILITY_REPORT.md')"
Get-ChildItem $Lab -File | Sort-Object Name | Select-Object Name, Length | Format-Table -AutoSize
