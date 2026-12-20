$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$Lab = Join-Path $Project "build\feasibility_lab"
$AtlasOpt = (Resolve-Path (Join-Path $Project "..\own-hands-assets\tools\atlas_optimizer\run_atlas_optimizer.ps1")).Path

Write-Host "=== 1) BAKE via Atlas Optimizer (own-hands-assets) ==="
& $AtlasOpt -GameProject $Project `
    -Tres "res://assets/characters/hero/sword_combat.tres" `
    -Out $Lab `
    -Groups "presets/sword_combat.json"
Write-Host "BAKE_EXIT $LASTEXITCODE"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2) RUNTIME suite 50/100 x 5/8 ==="
& $Godot --path $Project "res://scenes/tests/feasibility/feasibility_test.tscn" -- --feasibility-suite
Write-Host "RUNTIME_EXIT $LASTEXITCODE"

Write-Host "REPORT: $(Join-Path $Lab 'FEASIBILITY_REPORT.md')"
Get-ChildItem $Lab -File | Sort-Object Name | Select-Object Name, Length | Format-Table -AutoSize
