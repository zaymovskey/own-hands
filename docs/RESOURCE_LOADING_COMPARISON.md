# RESOURCE_LOADING_COMPARISON

Сравнение двух способов использования **уже оптимизированных** атласов Own Hands.

| | Variant A | Variant B |
|---|---|---|
| Данные | JSON + PNG (`Atlas Optimizer`) | `SpriteFrames` `.tres` + shared atlas PNG |
| Загрузка | `Image.load_from_file` → `ImageTexture` / `AtlasTexture` | `ResourceLoader` |
| Кадры | runtime сборка region + margin (ox/oy), speed, duration, loop | то же, запечено в `.tres` |

- Источник атласов: `build/optimized/sword_combat` (не менялся).
- Lab A/B (`scenes/tests/resource_loading/`) **удалена**; bake B перенесён в `own-hands-assets/tools/spriteframes_bake/` (junction `tools/spriteframes_bake`).
- Не трогались: Atlas Optimizer, `player.gd`, основные сцены, исходные Pixor/PNG ассеты.

Исторический стенд сравнения больше не в репо. Production bake: `tools/pipelines/build_*_b.ps1` / `build_hero_locomotion.ps1`.

Generated: `2026-12-20T13:19:46`

---

## Pack (Variant B bake)

| Field | Value |
|---|---|
| atlases | 12 PNG (~34 MB on disk) |
| gear_sets | 3 независимых копии (отдельные пути → отдельные текстуры) |
| bake time | ~0.7–1.5 s |

| Group | anims | JSON bytes | group `.tres` | ExtResource atlases | per-anim `.tres` (probe) |
|---|---:|---:|---:|---|---|
| idle | 24 | 85 KB | 130 KB | **1** (`atlas_000`) | 24 files / 135 KB |
| spot | 48 | 32 KB | 47 KB | **1** | 48 files / 56 KB |
| walk | 192 | 463 KB | 706 KB | **8** | — |
| walk_tr | 6144 | 4.2 MB | **6.1 MB** | **all 12** | не генерировали (тысячи файлов) |

Текстуры **не дублируются** между group `.tres`: idle/spot/walk/walk_tr ссылаются на одни и те же `pack/atlases/atlas_XXX.png`.

---

## Runtime results

Условия: warmup 1.5 s + sample 4 s; hitch ≥ 33.3 ms; GPU = nvidia-smi; OS WS = WorkingSet процесса.  
Бюджет VRAM: free ≈ 5950 MB; theoretical RGBA walk_tr ≈ 355 MB → cap **3** gear sets.

| Case | load_ms | switch µs | FPS avg | FPS 1% low | hitches | OS WS MB | GPU after load | GPU sample | WS unload Δ |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| A agents=1 idle+walk gear=1 | 507 | 4.2 | 60.2 | 47.6 | 1 | 296 | 2251 | 2251 | 0 |
| A agents=50 idle+walk gear=1 | 518 | 3.2 | 60.0 | 48.6 | 1 | 381 | 2282 | 2281 | 8 |
| A agents=50 +walk_tr gear=1 | 714 | 4.5 | 60.0 | 51.9 | 1 | 378 | 2477 | 2442 | 4 |
| A agents=50 idle+walk gear=3 | 1512 | 4.4 | 59.9 | 51.7 | 2 | 382 | 2887 | 2850 | 0 |
| B agents=1 idle+walk gear=1 | 371 | 0.5 | 60.0 | 54.4 | 1 | 386 | 2850 | 2338 | 9 |
| B agents=50 idle+walk gear=1 | 316 | 0.3 | 60.0 | 54.4 | 1 | 411 | 2338 | 2338 | 28 |
| B agents=50 +walk_tr gear=1 | 705 | 0.4 | 60.2 | 54.4 | 1 | 441 | 2343 | 2343 | 37 |
| B agents=50 idle+walk gear=3 | 819 | 0.4 | 60.1 | 53.7 | 1 | 428 | 2759 | 2759 | 16 |
| B threaded load walk agents=1 | 64 | 1.0 | 59.7 | 54.3 | 1 | 377 | 2759 | 2338 | 0 |
| B per-anim idle (24 files) | 71 | — | — | — | — | 376 | 2338 | — | — |

CSV: `build/resource_loading_results/rl_comparison_*.csv`

---

## Сравнение по метрикам

### RAM / VRAM
- **FPS** при 1 и 50 агентах у A и B практически одинаков (~60 / 1% low ~48–54).
- **GPU used** растёт с числом atlas/gear: idle+walk≈+30–80 MB vs baseline процесса; +walk_tr ≈ +200 MB; **3 gear** ≈ +600 MB (A decode PNG, B imported + rebind).
- B держит чуть больший **OS Working Set** на тех же группах (SpriteFrames + import cache).

### Время первоначальной загрузки
- idle+walk: **A ~510 ms** (PNG decode) vs **B ~320–370 ms** (parse `.tres` + уже импортированные CompressedTexture2D).
- +walk_tr: **A 714 ms** vs **B 705 ms** (паритет — упирается в 12 атласов).
- 3 gear: **A 1512 ms** vs **B 819 ms** (A трижды декодирует PNG; B грузит group tres + перепривязку atlas на gear paths).

### Переключение анимаций
- Microbench 200×: **A ~3–4.5 µs** (новый `AtlasTexture` каждый раз) vs **B ~0.3–0.5 µs** (`get_frame_texture`).
- В игровом FPS разницы почти нет при 50 агентах.

### FPS / 1% low
- Паритет. Hitches единичные (часто первый кадр фазы).

### Выгрузка
- После drop refs: WS Δ у B заметнее (16–37 MB), у A часто ~0–8 MB (шум WS / отложенный GC `ImageTexture`). Явного «мгновенного» освобождения VRAM nvidia-smi не показывает в обоих случаях без полной смены residency.

### Общие текстуры
- Подтверждено: group `.tres` шарят ExtResource; walk_tr → 12 atlas, idle → 1, без копии PNG в каждом ресурсе.
- Независимые gear sets — отдельные файлы → отдельные GPU-копии (как и задумано для экипировки).

### Диск
- Group `.tres` ≈ 1.2–1.5× JSON по размеру метаданных; текстуры одни.
- Per-anim для idle дешевле по суммарному parse (71 ms / 24 файла), но для walk_tr это тысячи файлов + import hell — **не масштабируется**.

### Фоновая загрузка
- B: `load_threaded_request` для `walk` ≈ **64 ms** wall (пригодный API).
- A: аналогично можно вынести `Image.load_from_file` в WorkerThreadPool (в этом стенде A грузится синхронно, как feasibility cache miss).

---

## Recommendation

**Решение: Variant B как shipping packs** (`locomotion/`, `sword_combat/` под `assets/characters/hero/`). A — fallback.

SoT атласов: Atlas Optimizer JSON+PNG. B bake: `own-hands-assets/tools/spriteframes_bake/` (+ pipelines).  
Resident body + equipped gear atlases; не стримить mid-combat.
