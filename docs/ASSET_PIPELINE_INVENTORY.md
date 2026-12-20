# ASSET_PIPELINE_INVENTORY

Инвентаризация пайплайна производства ассетов **Own Hands** по репозиториям:

- `C:\_DATA\projects\own-hands\own-hands-assets`
- `C:\_DATA\projects\own-hands\own-hands-gd`

Составлено **только** по существующим скриптам, README и путям на диске.  
Отсутствующие этапы помечены **NOT FOUND**. Ничего не додумано.

Копия для удобства в игровом репо: `own-hands-gd/docs/ASSET_PIPELINE_INVENTORY.md`  
(источник истины — этот файл в `own-hands-assets`).

---

## Легенда статусов

| Тег | Значение |
|-----|----------|
| **WORKING** | Скрипт/документ есть; используется в текущей доставке |
| **TEST-ONLY** | Только `scenes/tests` / labs; не runtime основной игры |
| **LEGACY / AVOID** | Устарело или тяжёлый эталон; не для ежедневной работы |
| **PLANNED / EMPTY** | Слот в структуре есть; контента нет |
| **NOT FOUND** | Запрошено концептуально; в репо нет скрипта/дока |

---

## Визуальная схема (рабочий боевой путь)

```text
┌─────────────────────────────────────────────────────────────────────────────┐
│ own-hands-assets                                                            │
│                                                                             │
│  source/tripo/male_base.fbx + .fbm                                          │
│           │  (1) prep_mixamo → OBJ                                          │
│           ▼                                                                 │
│  Mixamo browser (ручная загрузка/скачивание)                                │
│           │  (6) retexture_mixamo                                           │
│           ▼                                                                 │
│  prepared FBX + .fbm  ◄─── combat SoT Blender                               │
│           │                 (4) export, (5) IK→FK bake                      │
│           ▼                                                                 │
│  Pixor families/*.pixor  (7–8 ручной GUI: клипы)                            │
│           │  (9) Export GUI → PNG + .tres                                   │
│           ▼                                                                 │
│  exports/pixor/great_sword/  или  great_sword_families/<family>/            │
│           │  (10–11) install / merge + манифесты                            │
└───────────┼─────────────────────────────────────────────────────────────────┘
            ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│ own-hands-gd                                                                │
│  assets/characters/hero/sword_combat.tres (+ PNG)                           │
│  assets/characters/hero/sword_combat_transitions_manifest.json              │
│           │  (12) Atlas Optimizer → build/optimized/...                     │
│           ├──────────────────────────────────────┐                          │
│           ▼                                      ▼                          │
│  (14 TEST) sword_combat_prototype          (14 MAIN) world.tscn             │
│            stress / feasibility labs              hero.tres (legacy loco)   │
│  (13) optimized packs: consumers = labs;          Optimized groups:         │
│       main game НЕ подключает build/optimized     NOT WIRED                 │
└─────────────────────────────────────────────────────────────────────────────┘
```

```mermaid
flowchart TD
  tripo[Tripo FBX + fbm] --> prep[prep_mixamo / run.ps1 prep]
  prep --> mixamo[Mixamo manual download]
  mixamo --> retex[retexture_mixamo]
  sot[Combat SoT blends] --> bake[prepare_combat_animations_for_pixor.py]
  bake --> fbx[prepare_combat_for_pixor.ps1]
  retex --> pixor[Pixor families GUI]
  fbx --> pixor
  pixor --> export[Pixor Export PNG tres]
  export --> merge[install or merge pipelines]
  merge --> gd[own-hands-gd sword_combat.tres]
  gd --> atlas[Atlas Optimizer]
  atlas --> opt[build/optimized]
  gd --> proto[TEST sword_combat_prototype]
  hero[hero.tres] --> world[MAIN world.tscn]
  opt --> feas[TEST feasibility lab]
```

---

## 1. Подготовка модели из Tripo и Mixamo

| Поле | Значение |
|------|----------|
| Статус | **WORKING** (база тела `male_base`) |
| Назначение | Tripo-меш → OBJ для загрузки в Mixamo; затем сырые анимированные FBX с Mixamo |
| Скрипт | `own-hands-assets/tools/scripts/prep_mixamo.py` через `run.ps1` |
| Рабочая директория | `own-hands-assets/tools/scripts` |
| Команда | `.\run.ps1 prep <mesh.fbx> [out.obj]` |
| Обязательные параметры | `<mesh.fbx>` |
| Входы | `characters/bodies/male_base/source/tripo/male_base.fbx` (+ рядом `male_base.fbm/`) |
| Выходы | OBJ для Mixamo (по умолчанию рядом с входом / 2-й аргумент). Документированный upload: `source/mixamo/upload.obj` |
| Сырые клипы Mixamo (на диске) | `source/mixamo/idle-raw.fbx`, `walk-raw.fbx`, `run-raw.fbx` |
| Вручную | Браузер Mixamo: upload OBJ → выбрать анимацию → download FBX |
| Авто | Headless Blender prep (`prep_mixamo.py`) |

Доказательства: `tools/scripts/run.ps1`, `characters/bodies/male_base/README.md`.

**Примечание:** в `male_base/README.md` встречается устаревший путь `own-hands-assets1` — актуальный корень: `own-hands-assets`.

---

## 2. Очистка и стандартизация скелета

| Поле | Значение |
|------|----------|
| Статус | **PARTIAL / TOOLING** (нет отдельного CLI «sanitize») |
| Назначение | Работа с Mixamo-костями / Sword_CTRL / позами в Blender |
| Что есть | Add-on `own-hands-assets/tools/blender/own_hands_animation_tools` (панель Own Hands: группы костей Mixamo, позы, стойки, Sword_CTRL IK, walk-tr) |
| Установка add-on | Сборка zip → Install from Disk |
| Рабочая директория (сборка) | `own-hands-assets/tools/blender/own_hands_animation_tools` |
| Команда сборки | `& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --command extension build --output-dir ..\dist --valid-tags=""` |
| Входы / выходы | Открытые SoT `.blend` под `great_sword_combat_stances/` |
| Вручную | Почти вся правка рига/анимации в UI Blender + add-on |
| Авто | Пакетные генераторы §4–5 (locomotion / walk-tr) |

**NOT FOUND:** отдельный one-shot CLI «очистить/стандартизировать скелет» вне Mixamo + add-on.

---

## 3. Подготовка эталонной модели и текстур

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Канонический вид `male_base` (текстуры Tripo) |
| Входы | `characters/bodies/male_base/source/tripo/male_base.fbm/` (`*_basecolor.png`, `*_normal.png`, roughness/metallic/rm) |
| Потребители | `retexture_mixamo.py`, `retexture_combat_batch.py`, Pixor model FBX + `.fbm` |
| Эталонная модель для combat Pixor (документировано) | `…/export/prepared/sword_idle_top.fbx` (+ `.fbm`) |
| Базовый loco Pixor (документировано в male_base README) | `working/blender/hero-idle.fbx`, `hero-walk.fbx` (+ `.fbm`) |
| Вручную | Хранить Tripo export; не переименовывать `.fbm` отдельно от stem FBX |
| Авто | Retexture-скрипты привязывают/копируют текстуры к prepared FBX |

---

## 4. Экспорт анимаций из Blender

### 4a. Combat SoT → export blend → per-clip FBX (**текущий combat**)

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Собрать export-копию SoT и выгрузить по одному FBX на Action |
| Рабочая директория | `…/great_sword_combat_stances` |
| Шаг A — скрипт | `scripts/prepare_combat_animations_for_pixor.py` |
| Шаг A — команда | `& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python .\scripts\prepare_combat_animations_for_pixor.py` |
| Шаг A — параметры | Нет CLI-аргументов (пути зашиты в скрипте) |
| Шаг A — выходы | `export/sword_combat_animations_pixor.blend`, `export/sword_combat_animations_pixor_manifest.json` |
| Шаг B — скрипт | `scripts/prepare_combat_for_pixor.ps1` → `export_combat_clips_fbx.py` + `retexture_combat_batch.py` |
| Шаг B — команда | `.\scripts\prepare_combat_for_pixor.ps1` |
| Шаг B — параметры | Опционально `-Only <action_name>` (например `sword_idle_right`) |
| Шаг B — входы | `export/sword_combat_animations_pixor.blend`, текстуры `source/tripo/male_base.fbm` |
| Шаг B — выходы | `export/prepared/*.fbx` + `*.fbm`; сырые: `export/prepared/_raw/` |
| Вручную | Не править SoT blends во время export-копии |
| Авто | Копия SoT → bake (§5) → per-clip FBX → retexture (§6) |

SoT blends (из combat README): idle loops, locomotion IK v2, spot gates, walk-tr ×768, sources/grip.

### 4b. Older great-sword diagonal locomotion pack

| Поле | Значение |
|------|----------|
| Статус | **WORKING** для старого sword-walk pack; **параллельно** combat-stances SoT |
| Скрипты | `great-sword/scripts/prepare_for_pixor.ps1`, `export_prepared_clips.py`, `run_blender.ps1`, `bake_*`, `sync_cycle_length.py`, … |
| Рабочая директория | `…/working/blender/great-sword/scripts` |
| Команда | `.\prepare_for_pixor.ps1` |
| Выходы | `…/great-sword/prepared/*.fbx` + `.fbm` |
| Документация | `great-sword/scripts/README.md` |

Для **нового combat** ориентир — §4a, не 4b.

---

## 5. Bake IK → FK

| Поле | Значение |
|------|----------|
| Статус | **WORKING** (combat Pixor path) |
| Назначение | Visual-bake grip IK на Mixamo deform bones в export-копии; SoT не трогает |
| Скрипт | `prepare_combat_animations_for_pixor.py` |
| Рабочая директория | `…/great_sword_combat_stances` |
| Команда | та же, что §4 шаг A |
| Входы | SoT: walk-tr / idle / loco / gates blends |
| Выходы | `export/sword_combat_animations_pixor.blend` (без `longsword_proxy`; IK запечён; constraints muted после bake) |
| Вручную | Авторство с IK в SoT |
| Авто | Bake на export-копии |

Также при авторинге: add-on Sword_CTRL / FK↔IK; archive-скрипты bake — **LEGACY**.

---

## 6. Ретекстуризация

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Mixamo FBX + Tripo textures → цветной FBX (~1.75 m) с `.fbm` |
| Общий скрипт | `tools/scripts/retexture_mixamo.py` через `run.ps1` |
| Рабочая директория | `own-hands-assets/tools/scripts` |
| Команда | `.\run.ps1 retexture <mixamo.fbx> <textures-dir> [out.fbx] [clip]` |
| Обязательные параметры | `<mixamo.fbx>`, `<textures-dir>` |
| Опционально | `[out.fbx]`; `[clip]` только если указан явный `out.fbx` (иначе clip из имени файла: `hero-walk.fbx` → `walk`) |
| Текстуры | `source/tripo/male_base.fbm` |
| Combat batch | `great_sword_combat_stances/scripts/retexture_combat_batch.py` (из `prepare_combat_for_pixor.ps1`) |
| Правило | Не переименовывать FBX после сборки; текстуры в matching `.fbm` |
| Пример (male_base README) | `.\run.ps1 retexture …\run-raw.fbx …\male_base.fbm …\hero-run.fbx` |
| Вручную | При необходимости скопировать basecolor/normal в `.fbm`, если Pixor не видит цвет (описано в male_base README) |
| Авто | Blender headless retexture |

---

## 7. Создание новых Pixor families

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Разбить тяжёлый monorepo / создать пустое семейство с теми же cameras/styles/transform/model |
| Split эталона | `working/pixor/scripts/split_great_sword_families.py` |
| Команда split | `py -3 .\split_great_sword_families.py` **или** `& "C:\Program Files\Blender Foundation\Blender 5.3\5.3\python\bin\python.exe" .\split_great_sword_families.py` |
| Рабочая директория | `…/working/pixor/scripts` |
| Вход split | `male_base_great_sword.pixor` (не изменяется) |
| Выход split | `families/male_base_great_sword_{idle,spot,walk,walk_tr}.pixor`, `_template_new_family.pixor`, `families/families_manifest.json` |
| Новое семейство | `.\new_pixor_family.ps1 -Name attacks` |
| Параметры | `-Name` обязателен (`^[a-z0-9_]+$`); `-Model` опционален |
| Выход new | `families/male_base_great_sword_{Name}.pixor`; export path → `exports/pixor/great_sword_families/{Name}/` |
| Вручную | Открыть family в Pixor; не менять style/cameras/transform/scale `1.5` / model |
| Авто | Генерация JSON `.pixor` |

---

## 8. Добавление FBX в Pixor

| Поле | Значение |
|------|----------|
| Статус | **WORKING (manual GUI)** |
| Назначение | Привязать prepared FBX к family-проекту |
| Скрипт | **NOT FOUND** (нет CLI добавления клипов) |
| Действие | Открыть `families/*.pixor` в Pixor; задать `model`; добавить пути в `clip_files` / `clips` |
| Входы | `export/prepared/*.fbx` (относительные пути как в JSON проекта) |
| Выходы | Обновлённый `.pixor` на диске |
| Вручную | Все правки клипов в Pixor UI (или правка JSON вручную — не скриптовано) |
| Авто | Только генераторы family-файлов (§7) |

---

## 9. Рендеринг и экспорт через GUI или CLI

| Поле | Значение |
|------|----------|
| Статус | **WORKING via Pixor GUI** |
| Назначение | Спрайт-листы PNG + Godot `SpriteFrames` `.tres` |
| Скрипт CLI в репо | **NOT FOUND** (нет checked-in headless Pixor render) |
| Настройки проекта | `export.formats: png, godot`; path вида `hero.png`; folders под `exports/pixor/…` |
| Выходы (полный combat эталон) | `exports/pixor/great_sword/hero_*.png` + `hero_*.tres` |
| Выходы (families) | `exports/pixor/great_sword_families/<family>/hero_*.png|.tres` |
| Выходы (base loco, README) | `exports/pixor/hero.png`, `hero.tres`, … |
| На диске сейчас | Папка `exports/pixor/great_sword/` **есть** (полный прошлый экспорт). Папка `great_sword_families/` в inventory **упомянута скриптами**, но на момент скана **может отсутствовать**, пока семейства не экспортированы из Pixor. `exports/pixor/locomotion/` — пустой слот. |
| Вручную | Export в приложении Pixor |
| Авто | Нет в этом репозитории |

---

## 10. Объединение экспортов семейств

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Склеить один или несколько Pixor export folders → один `sword_combat.tres` + PNG; не трогает `hero.tres` |
| Скрипт | `own-hands-assets/tools/pipelines/merge_pixor_family_exports_to_godot.ps1` |
| Redirect stub | `own-hands-gd/assets/characters/hero/merge_pixor_family_exports_to_godot.ps1` |
| Рабочая директория | `own-hands-assets/tools/pipelines` (или stub в gd) |
| Команда | `.\merge_pixor_family_exports_to_godot.ps1` |
| Параметры | `-Families idle,spot,walk,walk_tr` (default); `-Families …,attacks`; `-FamiliesRoot <path>`; `-SourceDir <single-folder>` (legacy); `-SkipAtlasOptimize`; `-GodotProject <path>` |
| Входы | `exports/pixor/great_sword_families/<family>/hero_*.png|.tres` **или** `-SourceDir` на один folder |
| Выходы | `own-hands-gd/assets/characters/hero/sword_combat_*.png`, `sword_combat.tres`, transitions manifest (§11) |
| Затем | Atlas Optimizer (§12), если не `-SkipAtlasOptimize` |
| Вручную | Сначала экспортировать нужные families из Pixor |
| Авто | Copy/renumber sheets, merge `.tres`, slim manifest, optional optimize |

### Альтернатива: полный прошлый export (один folder)

| Поле | Значение |
|------|----------|
| Скрипт | `tools/pipelines/install_sword_combat_from_pixor.ps1` |
| Stub | `own-hands-gd/assets/characters/hero/install_sword_combat_from_pixor.ps1` |
| Команда | `.\install_sword_combat_from_pixor.ps1` / `-SkipAtlasOptimize` |
| Источник | `exports/pixor/great_sword/` (hardcoded) |
| Когда | Пока families ещё не экспортированы; полный набор с прошлого GUI export |

---

## 11. Генерация манифестов

| Манифест | Кто пишет | Где | Кто читает |
|----------|-----------|-----|------------|
| `sword_walk_stance_transitions_ik_manifest.json` | Генерация walk-tr / add-on metadata | assets: `…/animations/transitions/` | install/merge (slim phase table) |
| `sword_walk_stance_transitions_ik_report.json` | То же | рядом | Отчёты / проверка |
| `export/sword_combat_animations_pixor_manifest.json` | `prepare_combat_animations_for_pixor.py` | assets export/ | Книгоучёт export blend |
| `sword_combat_transitions_manifest.json` | `install_…` / `merge_…` (Python inline) | `own-hands-gd/assets/characters/hero/` | `sword_combat_player.gd`, stress, feasibility |
| `families/families_manifest.json` | `split_great_sword_families.py` | pixor families/ | Справка по split |
| `export/prepared/_retexture_manifest.json`, `_raw/_export_manifest.json` | Combat prepare/retexture | prepared/ | Книгоучёт batch |
| Atlas: `catalog.json`, `groups/*.json`, `group_atlases.json`, `bake_stats.json` | Atlas Optimizer | `build/optimized/…` или lab | Feasibility runtime |

Отдельного «manifest-only» CLI нет — манифесты побочный продукт перечисленных скриптов.

---

## 12. Atlas Optimizer

| Поле | Значение |
|------|----------|
| Статус | **WORKING** |
| Назначение | Lossless crop → SHA-256 dedupe → shelf pack для Pixor `SpriteFrames`; pixel-verify |
| Расположение SoT | **`own-hands-assets/tools/atlas_optimizer/`** |
| Launcher | `run_atlas_optimizer.ps1` |
| Ядро | `atlas_optimizer.gd` + `atlas_optimizer_cli.gd` |
| Godot | Junction `own-hands-gd/tools/atlas_optimizer` → assets tool; запуск `--path own-hands-gd` |
| Рабочая директория | `own-hands-assets/tools/atlas_optimizer` |
| Команда (пример) | `.\run_atlas_optimizer.ps1 -Tres res://assets/characters/hero/sword_combat.tres -Out build/optimized/sword_combat -Groups presets/sword_combat.json` |
| Batch | `.\run_atlas_optimizer.ps1 -Batch batch_examples/hero_and_combat.json` |
| Параметры | `-Tres` + `-Out` **или** `-Batch`; `-Groups`; `-Cell` (128); `-AtlasMaxW`/`H` (2048/4096); `-GameProject`; `-Godot` |
| Обязательные | Либо пара Tres/Out, либо Batch |
| Выходы | Под `own-hands-gd/build/…` (или абсолютный `-Out`) |
| Presets | `presets/sword_combat.json`, `hero_locomotion.json`, `default.json` |
| Exit codes | `0` OK, `1` usage/load, `2` pixel-verify mismatch |
| Вызывающие | install/merge pipelines; `own-hands-gd/scenes/tests/feasibility/run_feasibility.ps1` → `build/feasibility_lab/` |
| Вручную | Не нужно при вызове из pipelines |
| Авто | Junction + headless Godot bake |

Исходные PNG/`.tres` **не изменяет**.

---

## 13. Установка оптимизированных ассетов в Godot

| Поле | Значение |
|------|----------|
| Статус | **WORKING** для SpriteFrames install; optimized atlases пишутся в `build/` |
| SpriteFrames путь | install/merge → `assets/characters/hero/sword_combat.*` |
| Optimized путь | Atlas Optimizer → `build/optimized/sword_combat/` (или feasibility lab) |
| Команды | см. §10 и §12 |
| Вручную | При необходимости открыть Godot один раз для imports; запуск install/merge |
| Авто | Merge + optional optimize |

**Факт:** `world.tscn` / `player.tscn` / `enemy.tscn` используют **`hero.tres`**, не `sword_combat.tres` и не `build/optimized/*`.  
Optimized packs сегодня потребляют **test/feasibility** loaders.

### Variant B bake (SpriteFrames из lab)

| Поле | Значение |
|------|----------|
| SoT | `own-hands-assets/tools/spriteframes_bake/` |
| Junction | `own-hands-gd/tools/spriteframes_bake` → assets tool |
| Pipelines | `build_hero_locomotion.ps1`, `build_sword_combat_b.ps1` |
| Выходы | `assets/characters/hero/locomotion/`, `assets/characters/hero/sword_combat/` |
| Вход | `build/optimized/hero_locomotion`, `build/optimized/sword_combat` |

---

## 14. Загрузка и воспроизведение в игре

| Потребитель | Ассет | Статус |
|-------------|-------|--------|
| `scenes/world/world.tscn` → `player/player.tscn` / `enemy.tscn` | `res://assets/characters/hero/hero.tres` | **WORKING (legacy locomotion)** |
| `scenes/tests/sword_combat_prototype.tscn` | `sword_combat.tres` + `sword_combat_transitions_manifest.json` | **TEST / prototype WORKING** |
| `scenes/tests/stress/*` | Mega `sword_combat.tres` (+ sheets); «optimized» = layer sync path, **не** Atlas Optimizer | **TEST-ONLY** |
| `scenes/tests/feasibility/*` | Bake Atlas Optimizer → `build/feasibility_lab/`; runtime suite | **TEST-ONLY** |
| `scenes/tests/asset_memory/*` | Читает `sword_combat.*` (не пишет в `res://assets`) → `build/asset_memory_lab/` | **TEST-ONLY** |
| Production player на Atlas Optimizer groups | — | **NOT WIRED** |

### Команды тест-раннеров (gd)

| Lab | Команда (из соответствующих `.ps1`) | Workdir |
|-----|--------------------------------------|---------|
| Feasibility bake+suite | `.\run_feasibility.ps1` | `scenes/tests/feasibility` |
| Stress suite | `.\run_stress_suite.ps1` | `scenes/tests/stress` |
| Asset memory | `.\run_asset_memory_lab.ps1` | `scenes/tests/asset_memory` |
| Prototype | Открыть `sword_combat_prototype.tscn` в Godot | — |

Управление прототипом: `scenes/tests/README.md` (WASD, ←↑→ стойки, T focus).

---

## Карта запрошенных тем 1–14

| # | Тема | Раздел | Статус в репо |
|---|------|--------|---------------|
| 1 | Tripo + Mixamo | §1 | WORKING |
| 2 | Skeleton cleanup | §2 | Add-on; CLI sanitize NOT FOUND |
| 3 | Эталон / текстуры | §3 | WORKING |
| 4 | Export из Blender | §4 | WORKING |
| 5 | IK → FK | §5 | WORKING (export copy) |
| 6 | Retexture | §6 | WORKING |
| 7 | Pixor families | §7 | WORKING |
| 8 | FBX → Pixor | §8 | Manual GUI |
| 9 | Pixor render | §9 | GUI; CLI NOT FOUND |
| 10 | Merge families | §10 | WORKING |
| 11 | Manifests | §11 | WORKING (side-effect) |
| 12 | Atlas Optimizer | §12 | WORKING (в assets) |
| 13 | Install в Godot | §13 | WORKING SpriteFrames; optimized → build |
| 14 | Play | §14 | Prototype + legacy world |

---

## LEGACY / AVOID — чем не пользоваться для новой работы

| Элемент | Почему |
|---------|--------|
| `working/pixor/male_base.pixor` | Полный monorepo; UI лагает (README: архив) |
| Ежедневное открытие `male_base_great_sword.pixor` | ~801 клип; использовать `families/*` |
| `great_sword_combat_stances/archive/**` | Эксперименты, старый SLERP walk-tr, inspect/fix |
| `great-sword/scripts` diagonal pack как SoT combat | Старая locomotion prep; combat — `great_sword_combat_stances` |
| `tools/scripts/Как пользоваться.md` дерево `hero/` | Исторические пути; ориентир — `male_base/README.md` + `run.ps1` |
| Дубликаты `tools/run.ps1` / `tools/prep_mixamo.py` рядом с `tools/scripts/` | Копии; канон в docs — `tools/scripts` |
| Копия Atlas Optimizer внутри gd (не junction) | SoT только в assets; junction — единственная связка |
| Mega `sword_combat.tres` как долгосрочная VRAM-стратегия | Labs: огромный footprint; scale → grouped optimized atlases |
| `feasibility_bake.gd` | Deprecated wrapper вокруг того же Atlas Optimizer |

---

## TEST-ONLY (`own-hands-gd`)

| Путь | Роль |
|------|------|
| `scenes/tests/sword_combat_*` | Combat prototype |
| `scenes/tests/stress/*` | Crowd/layer stress |
| `scenes/tests/feasibility/*` | Grouped atlas runtime + reports |
| `scenes/tests/asset_memory/*` | VRAM/audit labs |
| `docs/*_REPORT.md`, `build/*_lab/`, `build/stress_results/` | Выводы labs (часто gitignored build) |

Не требуются для shipping `world.tscn` locomotion.

---

## PLANNED / EMPTY (слоты без контента)

| Путь | Notes |
|------|-------|
| `great_sword_combat_stances/animations/attacks/` | Только `.gitkeep` |
| `great_sword_combat_stances/animations/parries/` | Только `.gitkeep` |
| `sources/rig/`, `sources/reference_poses/` | Резерв, пусто |
| `exports/pixor/locomotion/` | Пустой export slot |
| Family `.pixor` для attacks/parry | Появляются после `new_pixor_family.ps1 -Name …` |
| Main-game loader `build/optimized/*` | Не реализован в production scenes |
| Scaffold folders (`characters/hair`, `equipment`, …) | Пустые заготовки дерева ассетов |

---

## Где живут production-скрипты

| Инструмент | Путь |
|------------|------|
| Atlas Optimizer | `own-hands-assets/tools/atlas_optimizer/` |
| SpriteFrames bake (B) | `own-hands-assets/tools/spriteframes_bake/` |
| Install sword_combat | `own-hands-assets/tools/pipelines/install_sword_combat_from_pixor.ps1` |
| Merge families | `own-hands-assets/tools/pipelines/merge_pixor_family_exports_to_godot.ps1` |
| Locomotion / combat B | `build_hero_locomotion.ps1`, `build_sword_combat_b.ps1` |
| Mixamo prep/retexture | `own-hands-assets/tools/scripts/` |
| Blender add-on | `own-hands-assets/tools/blender/own_hands_animation_tools/` |
| Combat SoT scripts | `…/great_sword_combat_stances/scripts/` |
| Pixor family scripts | `…/working/pixor/scripts/` |

**Stubs в gd:** `assets/characters/hero/*.ps1` → pipelines.  
**Junction в gd:** `tools/atlas_optimizer`, `tools/spriteframes_bake` → assets tools.

**Правильно остаётся в own-hands-gd:** runtime сцены, prototype player, stress/feasibility runners (нужен game project).

---

## Quick command cheat sheet

```powershell
# 1+6 — prep / retexture
cd C:\_DATA\projects\own-hands\own-hands-assets\tools\scripts
.\run.ps1 prep <mesh.fbx> [out.obj]
.\run.ps1 retexture <mixamo.fbx> <…\male_base.fbm> <out.fbx> [clip]

# 4+5+6 — combat prepare for Pixor
cd C:\_DATA\projects\own-hands\own-hands-assets\characters\bodies\male_base\working\blender\great-sword\great_sword_combat_stances
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python .\scripts\prepare_combat_animations_for_pixor.py
.\scripts\prepare_combat_for_pixor.ps1
.\scripts\prepare_combat_for_pixor.ps1 -Only sword_idle_right

# 7 — Pixor families
cd C:\_DATA\projects\own-hands\own-hands-assets\characters\bodies\male_base\working\pixor\scripts
.\new_pixor_family.ps1 -Name attacks
& "C:\Program Files\Blender Foundation\Blender 5.3\5.3\python\bin\python.exe" .\split_great_sword_families.py

# 8–9 — вручную в Pixor GUI (Export)

# 10–13 — install / merge + Atlas Optimizer
cd C:\_DATA\projects\own-hands\own-hands-assets\tools\pipelines
.\install_sword_combat_from_pixor.ps1
.\merge_pixor_family_exports_to_godot.ps1 -Families idle,spot,walk,walk_tr,attacks

# 12 — Atlas Optimizer only
cd C:\_DATA\projects\own-hands\own-hands-assets\tools\atlas_optimizer
.\run_atlas_optimizer.ps1 -Batch batch_examples\hero_and_combat.json

# 14 TEST — feasibility
cd C:\_DATA\projects\own-hands\own-hands-gd\scenes\tests\feasibility
.\run_feasibility.ps1
```
