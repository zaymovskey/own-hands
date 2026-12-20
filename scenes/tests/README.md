# Sword combat prototype

Scene: `sword_combat_prototype.tscn`  
Player: `sword_combat_player.gd`

## Controls

| Input | Action |
| --- | --- |
| WASD | Move + body facing (iso) |
| ← ↑ → | Left / top / right stance |
| T | Focus lock on enemy (facing toward him) |

## Assets

SpriteFrames: `res://assets/characters/hero/sword_combat.tres`  
Phase table: `res://assets/characters/hero/sword_combat_transitions_manifest.json`

Install from Pixor export (also runs Atlas Optimizer → `build/optimized/sword_combat`):

```powershell
cd ..\..\assets\characters\hero
.\install_sword_combat_from_pixor.ps1
# .\install_sword_combat_from_pixor.ps1 -SkipAtlasOptimize
```

Does **not** replace legacy `hero.tres` used by `world.tscn`.

Atlas Optimizer (any SpriteFrames): `../own-hands-assets/tools/atlas_optimizer/README.md`.

## Prototype limits

- Walk start/stop mid-transition: current transition clip finishes, then idle/walk in the new stance.
- Stance pressed during a transition is queued (last wins); no interrupt/blend.
