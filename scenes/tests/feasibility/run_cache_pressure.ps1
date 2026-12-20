$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$Lab = Join-Path $Project "build\feasibility_lab"
$AtlasDir = Join-Path $Lab "atlases"
$GearRoot = Join-Path $Lab "gear_sets"

if (-not (Test-Path (Join-Path $Lab "catalog.json"))) {
    Write-Error "Missing bake output in $Lab — run bake first."
    exit 1
}

Write-Host "=== Prepare 8 independent gear atlas sets (file copies of optimized atlases) ==="
$atlases = Get-ChildItem $AtlasDir -Filter "atlas_*.png" -File
if ($atlases.Count -lt 1) { Write-Error "No atlases in $AtlasDir"; exit 1 }

for ($s = 0; $s -lt 8; $s++) {
    $dest = Join-Path $GearRoot ("set_{0}" -f $s)
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    foreach ($a in $atlases) {
        $target = Join-Path $dest $a.Name
        if (-not (Test-Path $target) -or (Get-Item $target).Length -ne $a.Length) {
            Copy-Item -LiteralPath $a.FullName -Destination $target -Force
        }
    }
    Write-Host ("  set_{0}: {1} atlases" -f $s, $atlases.Count)
}

$gearBytes = (Get-ChildItem $GearRoot -Recurse -Filter "atlas_*.png" | Measure-Object -Property Length -Sum).Sum
Write-Host ("Gear sets disk: {0:N1} MB" -f ($gearBytes / 1MB))

Write-Host "=== CACHE-PRESSURE runtime 50x5 / 8 real sets / 160MB budget ==="
& $Godot --path $Project "res://scenes/tests/feasibility/feasibility_test.tscn" -- --feasibility-cache-pressure
Write-Host "PRESSURE_EXIT $LASTEXITCODE"

Write-Host "REPORT: $(Join-Path $Lab 'FEASIBILITY_REPORT.md')"
exit $LASTEXITCODE
