# Redirect: production merge lives in own-hands-assets.
#   ..\..\..\..\own-hands-assets\tools\pipelines\merge_pixor_family_exports_to_godot.ps1

[CmdletBinding()]
param(
    [string]$FamiliesRoot = "C:\_DATA\projects\own-hands\own-hands-assets\characters\bodies\male_base\exports\pixor\great_sword_families",
    [string]$SourceDir = "",
    [string[]]$Families = @("idle", "spot", "walk", "walk_tr"),
    [switch]$SkipAtlasOptimize,
    [string]$GodotProject = ""
)

$ErrorActionPreference = "Stop"
$Target = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..\own-hands-assets\tools\pipelines\merge_pixor_family_exports_to_godot.ps1")).Path
$args = @{}
if ($FamiliesRoot) { $args["FamiliesRoot"] = $FamiliesRoot }
if ($SourceDir) { $args["SourceDir"] = $SourceDir }
if ($Families) { $args["Families"] = $Families }
if ($SkipAtlasOptimize) { $args["SkipAtlasOptimize"] = $true }
if ($GodotProject) { $args["GodotProject"] = $GodotProject }
& $Target @args
exit $LASTEXITCODE
