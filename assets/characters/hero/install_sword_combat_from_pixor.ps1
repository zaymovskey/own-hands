# Redirect: production installer lives in own-hands-assets.
#   ..\..\..\..\own-hands-assets\tools\pipelines\install_sword_combat_from_pixor.ps1
#
#   .\install_sword_combat_from_pixor.ps1
#   .\install_sword_combat_from_pixor.ps1 -SkipAtlasOptimize

[CmdletBinding()]
param([switch]$SkipAtlasOptimize)

$ErrorActionPreference = "Stop"
$Target = Join-Path $PSScriptRoot "..\..\..\..\own-hands-assets\tools\pipelines\install_sword_combat_from_pixor.ps1"
$Target = (Resolve-Path $Target).Path
if ($SkipAtlasOptimize) {
    & $Target -SkipAtlasOptimize
} else {
    & $Target
}
exit $LASTEXITCODE
