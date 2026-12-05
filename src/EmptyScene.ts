import Phaser from "phaser";
import { normalize2d } from "./normalize2d";

/**
 * Пока вся «игра» живёт в сцене — так проще увидеть цикл кадра.
 * Позже вынесем правила в Simulation.
 */
export class EmptyScene extends Phaser.Scene {
  private box!: Phaser.GameObjects.Rectangle;
  private wasd!: {
    W: Phaser.Input.Keyboard.Key;
    A: Phaser.Input.Keyboard.Key;
    S: Phaser.Input.Keyboard.Key;
    D: Phaser.Input.Keyboard.Key;
  };

  /** Пикселей в секунду — скорость привязана ко времени, не к FPS. */
  private readonly speed = 200;

  constructor() {
    super({ key: "EmptyScene" });
  }

  create(): void {
    this.cameras.main.setBackgroundColor("#151719");
    this.cameras.main.centerOn(0, 0);

    // Сохраняем ссылку — в update будем двигать этот же объект.
    this.box = this.add.rectangle(0, 0, 80, 80, 0xc4c8cc);
    this.wasd = this.input.keyboard!.addKeys("W,A,S,D") as typeof this.wasd;
  }

  /**
   * Phaser вызывает update каждый кадр экрана.
   * delta — сколько миллисекунд прошло с прошлого кадра (бывает разным).
   */
  update(_time: number, delta: number): void {
    let dx = 0;
    let dy = 0;
    if (this.wasd.D.isDown) dx += 1;
    if (this.wasd.A.isDown) dx -= 1;
    if (this.wasd.S.isDown) dy += 1;
    if (this.wasd.W.isDown) dy -= 1;

    const dir = normalize2d(dx, dy);
    if (dir.x === 0 && dir.y === 0) {
      return;
    }

    const deltaSeconds = delta / 1000;
    this.box.x += dir.x * this.speed * deltaSeconds;
    this.box.y += dir.y * this.speed * deltaSeconds;
  }
}
