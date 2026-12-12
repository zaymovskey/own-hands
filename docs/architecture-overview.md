# Архитектура: main → сцена → state / view

Схема того, как сейчас устроен кадр: кто кого создаёт, что вызывается когда, где логика, где картинка.

## Слои

```mermaid
flowchart TB
  subgraph phaser["Phaser (движок)"]
    main["main.ts\nсоздаёт Phaser.Game"]
    scene["EmptyScene\nпульт + монитор"]
  end

  subgraph logic["Логика (без Phaser)"]
    clock["FixedStepRunner\nчасы 1/60 с"]
    state["GameState\nдвижение, коллизии"]
    box["Box\nx, y, w, h"]
  end

  subgraph view["Картинка (только Phaser)"]
    boxView["BoxView\nспрайт ↔ Box"]
  end

  main --> scene
  scene --> clock
  scene --> state
  scene --> boxView
  state --> box
  boxView -.->|"читает позицию"| box
```

**Идея разделения:** `GameState` / `Box` не знают про спрайты. `BoxView` не двигает мир — только рисует то, что уже посчитал state.

## Жизненный цикл

```mermaid
sequenceDiagram
  participant Main as main.ts
  participant Phaser as Phaser.Game
  participant Scene as EmptyScene
  participant State as GameState
  participant Clock as FixedStepRunner
  participant View as BoxView

  Main->>Phaser: new Game({ scene: EmptyScene })
  Phaser->>Scene: create() один раз
  Scene->>State: new GameState()
  Scene->>Clock: new FixedStepRunner()
  Scene->>View: new BoxView(player / wall)
  Scene->>View: syncViews() первый раз

  loop каждый кадр Phaser
    Phaser->>Scene: update(delta)
    Scene->>Scene: getMove() WASD
    Scene->>State: setMove(move)
    Scene->>Clock: tick(delta, step)
    opt накопилось ≥ 1/60 с
      Clock->>State: step()  (0 / 1 / N раз)
    end
    Scene->>View: syncViews()
  end
```

## Один кадр `update` подробнее

```mermaid
flowchart LR
  A["getMove()"] --> B["state.setMove"]
  B --> C["clock.tick"]
  C -->|"время есть"| D["state.step"]
  C -->|"ещё рано"| E["шагов 0"]
  D --> F["syncViews"]
  E --> F
  F --> G["BoxView.sync\nспрайт.x/y = box"]
```

- `setMove` — **каждый** кадр Phaser (актуальные кнопки).
- `step` — только по часам; за кадр может быть 0, 1 или несколько вызовов.
- `syncViews` — снова **каждый** кадр, уже после возможных шагов.

## Что в каком файле

| Слой | Файл | Роль |
|------|------|------|
| Вход | `main.ts` | Создаёт игру, отдаёт сцену |
| Пульт + монитор | `EmptyScene.ts` | WASD, `setMove`, тики, sync |
| Часы | `FixedStepRunner.ts` | Копилка времени → шаг 1/60 с |
| Правила | `GameState.ts` | Движение, коллизии; без Phaser |
| Данные | `Box.ts` | Позиция / размер |
| Картинка | `BoxView.ts` | Phaser-спрайт ↔ `Box` |
