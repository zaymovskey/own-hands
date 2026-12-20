# ASSET_MEMORY_REPORT

Generated: 2026-12-20  
Lab: `build/asset_memory_lab/`  
Source: `res://assets/characters/hero/sword_combat*` (**not modified**)  
Test copies only under the lab folder.

---

## 1. Baseline audit (real measurements)

| Metric | Value |
|--------|-------|
| Sheets | **201** PNG |
| PNG on disk | **48.74 MB** |
| Imported `.ctex` on disk | **15.97 MB** |
| `sword_combat.tres` | **6.23 MB** |
| AtlasTexture entries / frame instances | **28 416** |
| Unique frame hashes (approx) | **27 293** |
| Duplicate frame instances | **1 123** (~**4.0%** dedupe potential) |
| Empty frames | **0** |
| Sheet opaque ratio (4× sampled) | **7.9%** |
| Frame content fill (`used_rect` / 128² cell) | **17.4%** |
| Sample sheet size | **3072×4096** (others often 512×4096 / 2048×4096) |
| Theoretical RGBA8 sum (all sheets) | **1.93 GB** |
| Import | `compress/mode=0` Lossless, `vram_texture=false` |

Sheet table: `baseline_sheets.csv`.

### Live VRAM (Compatibility / RTX 4070)

| Probe | VRAM |
|-------|------|
| Boot | 12.9 MB |
| SpriteFrames with **only sheet 1** | **+64.0 MB** |
| Full `sword_combat.tres` (201 deps) | **~2650 MB** (Δ ≈ **2595–2637 MB**) |
| Remove sprite, keep SpriteFrames ref | still ~2650 MB |
| Unref SpriteFrames | **back to ~12.9 MB** |

**Conclusion:** one mega-`SpriteFrames` retains **all** atlas dependencies while referenced. Releasing the resource frees VRAM. Partial libraries work only if they are **separate** resources (sheet-1-only cost 64 MB, not 2.6 GB).

---

## 2. Optimization variants (test copy of **12** sheets)

Originals untouched. Copies in `src_copy/`, outputs in `opt_*`.

| Variant | Disk PNG | Theoretical RGBA8 | Notes |
|---------|----------|-------------------|-------|
| Baseline copy | 3159 KB | 184.0 MB | as-is |
| **Crop** transparent cell margins + shelf pack | **2256 KB** | **31.8 MB** | ~**82.7%** empty cell pixels removed; pivots in `*.pivots.json` |
| **Dedupe** identical 128² cells + pack | **2235 KB** | **27.1 MB** | 2380 unique / 2400 nonempty placements on sample |
| Dedupe atlas uploaded (measured) | — | **+~27–36 MB** VRAM | lab atlas only |

### GPU block compression (unique packed atlas)

| Format | Blob size | Changed-pixel ratio | Pixel-art safe? |
|--------|-----------|---------------------|-----------------|
| PNG RGBA8 | 2.29 MB | 0 | **yes** |
| S3TC | 7.1 MB | **0.43** | **no** |
| ETC2 | 7.1 MB | **0.37** | **no** |
| BPTC | 7.1 MB | **0.12** | **no** |

Block compression destroys pixel-art edges/colors on this content. Prefer lossless atlases.

---

## 3. Gear library size estimates (50 / 100 / 200 items)

### Assumptions (explicit)

| ID | Meaning |
|----|---------|
| **A** | Each item = **full unique clone** of the entire body combat atlas set (worst case). |
| **B** | Each item = body set after **crop** (sample crop retained ≈ 31.8/184 ≈ **17.3%** of sheet RGBA; matches ~17.4% frame fill). |
| **C** | Shared timeline; each item adds **40%** unique cropped pixels vs a full cropped overlay. |
| **D** | Gear only for **idle+walk** ≈ **8%** of frame instances, then cropped like B. |
| **Body shared** | One shared body library (theoretical RGBA **1.93 GB**; measured resident **~2.65 GB**). |

| Items | A worst RGBA | B cropped | C 40% layer | D subset | Body shared (theor.) |
|-------|--------------|-----------|-------------|----------|----------------------|
| 50 | **104 GB** | **18 GB** | **7.2 GB** | **1.4 GB** | 2.07 GB |
| 100 | **207 GB** | **36 GB** | **14 GB** | **2.9 GB** | 2.07 GB |
| 200 | **415 GB** | **72 GB** | **29 GB** | **5.8 GB** | 2.07 GB |

**Practical reading:** A/B are not shippable. C still needs streaming/LRU at 100+. D + shared body + cache is the sane default. Disk PNG scales far less than decoded RGBA/VRAM.

---

## 4. Partial loading

- `ResourceLoader.get_dependencies(sword_combat.tres)` → **201** textures.
- Load + draw → **~2.65 GB** VRAM; unref → back to boot.
- Separate SpriteFrames for sheet 1 only → **+64 MB**.

**Yes**, partial loading works — **not** while everything is one `SpriteFrames`. Split by clip family or stream atlases.

---

## 5. Synthetic gear cache (no hundreds of full clones)

- **8** items from a **1024² crop** of `sword_combat_1.png` (recolor + stamp) in `synthetic_gear/`.
- LRU **cache_limit = 3**.
- Theoretical RGBA8: **4 MB/item**, **12 MB** for 3 slots.
- Compatibility `RENDER_VIDEO_MEM_USED` did not register runtime `ImageTexture` (monitor limitation); imported sheet via `load()` did (+64 MB). Trust theoretical cache math + imported-texture probes.
- Rule: **cache slots × layer size**, never **item_count × full combat pack**.

---

## 6. Conclusions

1. **Disk is cheap** (~49 MB PNG); **VRAM is not** (~2.65 GB full combat SpriteFrames).
2. **Crop** is high value (~80%+ empty margin in cells on the sample); keep pivot offsets.
3. **Dedupe** inside body is modest (~4%) but worth doing before multiplying gear.
4. **S3TC/ETC2/BPTC** unsuitable for this pixel art.
5. **Mega SpriteFrames = all atlases resident**; split/stream to bound VRAM.
6. **50–200 unique full overlays** of the combat set will not fit; use shared body + cropped layers + subset clips + LRU.
7. Production assets were not overwritten; lab only under `build/asset_memory_lab/`.

---

## Files

| Path | Role |
|------|------|
| `ASSET_MEMORY_REPORT.md` | this report |
| `metrics_cpu.json` | audit + variants |
| `metrics_vram.json` | live VRAM |
| `baseline_sheets.csv` | per-sheet stats |
| `src_copy/` | 12-sheet test copy |
| `opt_crop/` | cropped packs + pivots |
| `opt_dedupe_pack/` | unique-cell atlas |
| `opt_formats/` | compression probes |
| `synthetic_gear/` | 8 synthetic items |

Re-run: `scenes/tests/asset_memory/run_asset_memory_lab.ps1`
