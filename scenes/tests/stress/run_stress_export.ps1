# Own Hands — export Windows build with stress scene as entry, run auto-suite, restore project.godot.
$ErrorActionPreference = "Stop"
$Godot = "C:\_DATA\portable-apps\Godot\Godot_v4.8-stable_win64_console.exe"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$ProjectGodot = Join-Path $Project "project.godot"
$OutDir = Join-Path $Project "build\stress_windows"
$Exe = Join-Path $OutDir "OwnHandsStress.exe"
$StressMain = "res://scenes/tests/stress/stress_test.tscn"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$original = Get-Content -Raw -Path $ProjectGodot
$backup = "$ProjectGodot.stress_bak"
Set-Content -Path $backup -Value $original -NoNewline

try {
  if ($original -match 'run/main_scene="[^"]+"') {
    $patched = $original -replace 'run/main_scene="[^"]+"', "run/main_scene=`"$StressMain`""
  } else {
    throw "run/main_scene not found in project.godot"
  }
  Set-Content -Path $ProjectGodot -Value $patched -NoNewline

  Write-Host "Exporting Windows desktop → $Exe (main=$StressMain)"
  & $Godot --headless --path $Project --export-release "Windows Desktop Stress" $Exe
  Write-Host "EXPORT_EXIT $LASTEXITCODE"
} finally {
  Set-Content -Path $ProjectGodot -Value $original -NoNewline
  Remove-Item $backup -Force -ErrorAction SilentlyContinue
  Write-Host "Restored project.godot main_scene"
}

if (-not (Test-Path $Exe)) {
  Write-Host "Export failed (export templates missing?). Use run_stress_suite.ps1 for editor run."
  exit 1
}

Write-Host "Running exported build with --auto-suite"
& $Exe -- --auto-suite
Write-Host "RUN_EXIT $LASTEXITCODE"
