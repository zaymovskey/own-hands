# Stress diagnostic report — 2026-12-20

## Files

| File | What |
|------|------|
| `build/stress_results/stress_2026-12-20T01-24-44.csv` | Original full suite (**delta-based**, anomalous) |
| `build/stress_results/stress_diag_2026-12-20T09-19-51.csv` | Diag A/B/C × legacy/optimized (wall-clock) |
| `build/stress_results/stress_diag_after_2026-12-20T09-27-41.csv` | Optimized C_full after Sprite2D-slave fix |
| this report | Conclusions |

Warmup/sample: **2 s / 5 s wall-clock**.  
FPS columns: `fps_wall`, `fps_counted` (= frames ÷ wall sec), `fps_engine`.

---

## Anomaly 1 — layers inflate `cpu_physics_ms`

**Not collisions** (no `CollisionShape2D` on agents).

Legacy ran AI + anim + per-layer `play()`/`frame` sync inside `_physics_process`, so `TIME_PHYSICS_PROCESS` scaled with layers.

| agents×layers | A_anim legacy physics | A_anim optimized physics |
|---------------|----------------------|---------------------------|
| 25×1 | 6.2 ms | 0.06 ms |
| 25×5 | 25.5 ms | 0.05 ms |
| 25×8 | 55.0 ms | 0.05 ms |
| 100×8 | 90.6 ms | 0.07 ms |

A ≈ B ≈ C under multi-layer load ⇒ bottleneck was **anim/layer script in physics**, not movement.

---

## Anomaly 2 — flat 7.5 FPS

Old harness used `_process(delta)`. Under load Godot clamps physics accumulate to:

`8 / 60 s ≈ 133.33 ms → 7.5 FPS`

Original CSV `avg_frame_ms≈133.4` / `fps≈7.5` is that clamp, **not** real render rate.

Wall-clock diag shows real rates (e.g. legacy 100×8 C ≈ **3.2 FPS**). Column `delta_clamp_ms=133.33` keeps the explanation.

---

## Root causes

1. Metrics from clamped game `delta` (FPS / warmup / sample)  
2. Duplicate animation work per layer inside `_physics_process`  
3. Per-layer `AnimatedSprite2D.play()` on a shared ~6400-clip SpriteFrames  
4. Per-tick frame sync + shared `set_animation_loop` churn  
5. Character state effectively re-applied per layer instead of once  

---

## Fixes (stress scene only)

1. Wall-clock frame times + counted FPS; real-time phase timers  
2. State once per agent  
3. One body `AnimatedSprite2D`; slave layers = **Sprite2D** copying body frame texture (same overdraw, no N timelines)  
4. AI/anim in `_process`; mode C physics = `move_and_slide` only  
5. Isolation A/B/C + legacy path for A/B compare  
6. Main project / combat prototype **unchanged**

---

## Before → after (C_full, shared)

Legacy = old path. After = optimized + Sprite2D slaves (`stress_diag_after_*.csv`).

| config | legacy FPS | after FPS | legacy physics | after physics |
|--------|------------|-----------|----------------|---------------|
| 25×1 | 147 | **165** | 4.7 | 0.16 |
| 50×1 | 145 | **162** | 10.0 | 0.23 |
| 100×1 | 144 | **143** | 10.8 | 0.46 |
| 25×5 | 145 | **165** | 24.1 | 0.20 |
| 50×5 | 82 | **161** | 38.2 | 0.24 |
| 100×5 | 5.2 | **147** | 56.6 | 0.72 |
| 25×8 | 97 | **164** | 43.2 | 0.24 |
| 50×8 | 6.2 | **161** | 43.1 | 0.60 |
| 100×8 | 3.2 | **146** | 96.7 | 0.58 |

Layer scaling no longer collapses FPS in this matrix: cost is mostly **draw calls** (100×8 → ~742 draws) while physics stays &lt;1 ms.

---

## Takeaway

- Old 7.5 FPS plateau was a **measurement bug**.  
- Layer→physics spike was **script placement**, not physics/collisions.  
- With one anim timeline + display-only layers, 100 agents × 8 layers stays ~145 FPS on this machine.  
- Shared VRAM stays ~2.65 GB — confirmed.  
- Do not re-run 500–1000 until needed; those will still stress CPU/draws, but metrics will now be trustworthy.
