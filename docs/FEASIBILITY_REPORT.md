# FEASIBILITY_REPORT

Generated: 2026-12-20  
Lab: `build/feasibility_lab/`  
Source: `res://assets/characters/hero/sword_combat*` (**unchanged**)  
No lossy compression. Full animation set retained (**6408** clips).

---

## 1. Bake — lossless crop + dedupe + pack

| Metric | Value |
|--------|-------|
| Animations | **6408** |
| Frame instances | **28 416** |
| Unique cells (SHA-256 of 128²) | **27 715** |
| Pixel verify (restore crop → 128² vs source PNG) | **27 715 / 27 715 PASS** |
| Atlases written | **12** (2048×≤4096 PNG) |
| Atlas disk | **32.76 MB** (vs ~48.7 MB original PNG set) |
| Atlas RGBA8 theoretical | **354.9 MB** (vs **1.93 GB** original sheet RGBA sum) |
| Groups | idle **24** · walk **192** · spot **48** · walk_tr **6144** |
| Bake time | ~15.5 s |

### Preserved metadata

- Animation **names**, **loop**, **speed**, per-frame **duration** → `groups/*.json`
- Per-frame **pivot**: `ox,oy` inside original 128² cell; runtime offset `(-64+ox, -64+oy)` matches centered original placement
- Atlas UV rects for each frame reference

### Group → atlases (independent load sets)

| Group | Atlases required |
|-------|------------------|
| idle | 0 |
| spot | 0 |
| walk | 0,1,3,4,5,7,8,9 |
| walk_tr | 0–11 (all) |

Loading **idle alone** touches **1** atlas; full combat streaming still caps at **12** atlases / ~355 MB RGBA — not 201 original sheets / ~2.65 GB mega-`SpriteFrames`.

---

## 2. Runtime architecture under test

- **No** global `SpriteFrames` holding all textures
- `FeasibilityAnimLibrary` loads groups independently
- `FeasibilityTextureCache`: LRU, budget **384 MB** (accounted as `w×h×4`), group **prefetch**
- Agents: WASD-like random move, facing, stance, walk/spot transitions, **synthetic gear** swaps (8 styles via layer modulate on shared frames — validates multi-set presentation without N× full overlay clones)
- Metrics: wall-clock FPS / 1% low, engine VRAM monitor, `OS.get_static_memory_usage`, **Windows WorkingSet** via PowerShell
- ImageTexture VRAM monitor caveat acknowledged; **resident_mb** + **OS WS** are the reliable memory signals

---

## 3. Runtime results (50 & 100 × 5 & 8 layers)

Warmup 2 s + sample 5 s wall-clock. Cache stats below are **during sample** after warmup prefetch (so misses≈0); first-load cost is `load_groups_ms`.

| Agents | Layers | FPS wall | FPS counted | 1% low | Avg ms | VRAM mon MB | RAM static MB | OS WS MB | Hits / miss / evict | Cache resident MB | Load groups ms |
|--------|--------|----------|-------------|--------|--------|-------------|---------------|----------|---------------------|-------------------|----------------|
| 50 | 5 | **163.8** | 163.8 | 148.8 | 6.11 | 486 | 132 | **263** | 243347 / 0 / 0 | **354.9** | 564 |
| 100 | 5 | **164.6** | 164.6 | 151.3 | 6.08 | 492 | 134 | **272** | 495381 / 0 / 0 | **354.9** | 530 |
| 50 | 8 | **165.0** | 165.0 | 157.4 | 6.06 | 492 | 133 | **280** | 243722 / 0 / 0 | **354.9** | 500 |
| 100 | 8 | **165.0** | 165.0 | 142.8 | 6.06 | 492 | 135 | **289** | 489891 / 0 / 0 | **354.9** | 499 |

CSV: `feasibility_runtime_2026-12-20T09-43-29.csv`

### First-load latencies (from log, before sample)

| Step | Typical |
|------|---------|
| idle group | ~60–70 ms |
| walk group | ~440–490 ms |
| walk_tr group | ~200–220 ms |
| spot group | ~0 ms (atlas already resident) |
| Total groups pin | ~**500–560 ms** |

---

## 4. Comparison vs mega SpriteFrames (ASSET_MEMORY_REPORT)

| Approach | Decoded / VRAM order | Notes |
|----------|----------------------|-------|
| One `sword_combat.tres` | **~2.65 GB** resident | 201 sheet deps always together |
| Grouped crop/dedupe + 384 MB cache | **~355 MB** RGBA budget, OS WS **~260–290 MB** | Full anim set; stream by group |
| Disk atlases | **33 MB** | vs 49 MB source PNG |

---

## 5. Verdict

**Feasible for desktop Own Hands combat presentation** at **50–100 characters × 5–8 layers** with this pipeline:

1. Lossless crop + dedupe + pack **passes pixel verify**
2. Split groups remove the mega-`SpriteFrames` residency trap
3. Texture cache + prefetch bound memory; steady FPS ~**165** with 1% low ≥**140** in this matrix
4. Gear/direction/stance/transition behaviour exercised under load
5. Unique full-overlay gear libraries remain out of scope (see ASSET_MEMORY_REPORT estimates); synthetic shared-frame gear is the scalable path

### Limits / honesty

- Sample-phase cache misses are ~0 because warmup prefetched all groups (worst-case residency ≈ full packed library). Tighter budgets or idle-only scenes would show eviction/miss latency; infrastructure is in place (`misses`, `evictions`, `last_miss_latency_ms`).
- Synthetic gear ≠ unique paper-doll atlases per item.
- Engine VRAM monitor for runtime `ImageTexture` remains noisy; prefer **cache resident MB** + **OS WorkingSet**.

---

## 6. How to reproduce

```powershell
.\scenes\tests\feasibility\run_feasibility.ps1
# cache-pressure only (no matrix):
.\scenes\tests\feasibility\run_cache_pressure.ps1
```

Outputs under `build/feasibility_lab/` (`atlases/`, `groups/`, `catalog.json`, `bake_stats.json`, CSV, this report).

## 7. Cache-pressure addendum (real gear texture sets)

Generated: 2026-12-20T10:01:44

Single extra run (matrix **not** re-executed).

### Setup

- Agents / layers: **50 × 5**
- Gear texture sets: **8** independent `ImageTexture` atlases derived from packed lab atlases (`build/feasibility_lab/gear_sets/set_N/`, copies of optimized atlases — not modulate of shared sprites)
- Cache budget: **160.0 MB** (167772160 bytes)
- Gear swaps during sample: every **0.55s** (plus loco/stance/facing as before)
- Sample wall: **9.6s** after 2.0s warmup
- Gear set files present: **true**

### Active set vs budget

| Metric | Value |
|--------|-------|
| One gear walk-set RGBA (atlases [0.0, 1.0, 3.0, 4.0, 5.0, 7.0, 8.0, 9.0]) | **254.47 MB** |
| Cache budget | **160.00 MB** |
| Active walk set fits budget? | **NO — streaming/eviction required** |

> **Active texture set does not fit the configured budget.** One walk gear-set (254.5 MB) exceeds 160.0 MB, so LRU eviction and reload are mandatory under load.

### Results

| Metric | Value |
|--------|-------|
| FPS wall | **0.3** |
| FPS counted | **0.3** |
| 1% low | **0.3** |
| Avg frame ms | 3184.300 |
| Max frame ms | **3328.57** |
| Hitches ≥33.3 ms | **3** |
| Hitches ≥50 ms | **3** |
| Sum hitch ms (≥33.3) | 9552.9 |
| Gear swaps in sample | **45** |
| Cache hits / misses / evictions | **149 / 151 / 151** |
| Miss latency last / max ms | 62 / **67** |
| Cache load time total ms | 9342 |
| Cache resident MB | 158.6 / 160.0 |
| VRAM monitor MB | 2089.6 (ImageTexture caveat) |
| RAM static MB | 132.4 |
| OS WorkingSet MB | **321.0** |
| Resident set ids (end) | `[0, 1, 2, 3, 7]` |

CSV: `C:/_DATA/projects/own-hands/own-hands-gd/build/feasibility_lab/feasibility_cache_pressure_2026-12-20T10-01-24.csv`

### Read

- **Active walk set does not fit the 160 MB budget** (254.5 MB needed) — called out explicitly above.
- Real multi-set residency works: **151 misses / 151 evictions** during sample; cache stayed at **~159 / 160 MB**; OS WorkingSet **~321 MB**.
- FPS ≈ **0.3** here is not a GPU fill-rate limit: it is **main-thread sync PNG→ImageTexture** under forced thrashing (9.3 s of miss IO in-sample, max frame **3.3 s**). §3’s ~165 FPS assumed shared sets + prefetch inside 384 MB.
- Practical implication: either keep **budget ≥ one active walk set (~255 MB)** and share body atlases across agents, or stream atlases **off the main thread** / keep concurrent unique gear sets within budget. Eight fully independent walk libraries under 160 MB is not interactive with sync loads.
- Zero miss/evict in §3 was an artifact of shared textures + full prefetch; this run stresses the opposite.
- No new animations/models; source `assets/` unchanged.

## 8. Cache-pressure unrestricted (no 160 MB cap)

Generated: 2026-12-20T10:14:02

Same scenario as §7 (**50×5**, **8** real gear atlas sets, gear swaps) but **without** the artificial 160 MB LRU cap. Sample **30 s** wall-clock. Matrix not re-run.

### Needed texture volume

| Scope | RGBA8 |
|-------|-------|
| One packed library (12 atlases) | 354.91 MB |
| One walk gear-set | **254.47 MB** |
| **8 × full library** (all groups) | **2839.25 MB** |
| 8 × walk-only | 2035.75 MB |
| OS GPU free before preload (`nvidia-smi`) | **6381 MB** / 8188 total |
| Preloaded before sample? | **true** (preload 6033 ms) |

### Results (30 s)

| Metric | Value |
|--------|-------|
| FPS wall | **162.8** |
| FPS counted | **162.8** |
| 1% low | **117.8** |
| Avg / max frame ms | 6.142 / **47.98** |
| Hitches ≥33.3 / ≥50 ms | 4 / 0 |
| Gear swaps in sample | **2712** |
| Cache hits / misses / evictions | **22726 / 0 / 0** |
| Evicts with live external refs | **0** |
| Sprite-held ImageTextures not in cache | **0** |
| Unique ImageTextures held by sprites | 36 |
| Cache resident MB | **2839.3** |
| Godot VRAM monitor MB | 3798.6 |
| OS GPU used before / after preload / sample end (`nvidia-smi`) | **1568 / 4366 / 4562 MB** |
| OS WorkingSet MB | **275.0** |
| RAM static MB | 133.0 |

CSV: `C:/_DATA/projects/own-hands/own-hands-gd/build/feasibility_lab/feasibility_cache_pressure_2026-12-20T10-13-23.csv`

### Why §7 showed cache resident 158.6 MB vs VRAM monitor 2089.6 MB

1. **Cache resident** counts only entries still in the LRU dict (`w×h×4`). Under the 160 MB cap it reported ~159 MB even though many more `ImageTexture`s had been created during thrash.
2. **Eviction ≠ GPU free.** Dropping a cache key only releases the cache’s RefCounted hold. Any `AtlasTexture` / `Sprite2D.texture` still pointing at that `ImageTexture` keeps the GPU RID alive. In §7 that produced “evicted” accounting while VRAM stayed hot. This unrestricted run had **0** evictions, **0** `evict_with_live_refs`, **0** sprite-held textures outside the cache — so no leak under the preload path.
3. **Cross-check with OS:** preload raised `nvidia-smi` used by **~2.8 GB** (1568 → 4366 MB), matching cache resident **2839 MB**. Godot’s `RENDER_VIDEO_MEM_USED` (3798 MB here, 2089 MB in §7) does **not** track that cleanly for runtime `ImageTexture` in Compatibility.
4. Prefer **`nvidia-smi` used/free deltas** (+ WorkingSet) for decisions; treat the engine VRAM monitor as diagnostic only.

### Read

- Artificial 160 MB limit removed; budget disabled for this addendum.
- Gear-swap / loco / stance logic unchanged; only preload + sample duration + OS GPU sampling differ.
- No new animations/models; source `assets/` unchanged.
