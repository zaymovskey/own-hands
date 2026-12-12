import type Phaser from "phaser";
import type { Box } from "./Box";

/** Картинка ящика: создаётся сценой, читает только данные Box. */
export class BoxView {
  private readonly rect: Phaser.GameObjects.Rectangle;

  constructor(scene: Phaser.Scene, box: Box, color: number) {
    this.rect = scene.add.rectangle(
      box.x,
      box.y,
      box.halfWidth * 2,
      box.halfHeight * 2,
      color,
    );
  }

  sync(box: Box): void {
    this.rect.setPosition(box.x, box.y);
    this.rect.setRotation(box.angle);
  }
}
