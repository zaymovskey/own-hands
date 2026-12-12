import type Phaser from "phaser";
import { Hero } from "./Hero";

export class HeroView {
  private readonly sprite: Phaser.GameObjects.Sprite;
  private readonly hitbox: Phaser.GameObjects.Rectangle;

  constructor(scene: Phaser.Scene, hero: Hero) {
    this.sprite = scene.add.sprite(hero.x, hero.y, "hero-idle-south");

    this.hitbox = scene.add.rectangle(
      hero.x,
      hero.y,
      hero.halfWidth * 2,
      hero.halfHeight * 2,
    );
    this.hitbox.setStrokeStyle(2, 0x00ff88);
    this.hitbox.setFillStyle();
  }

  sync(hero: Hero): void {
    this.sprite.setPosition(hero.x, hero.y);
    this.hitbox.setPosition(hero.x, hero.y);
    const walkKey = `hero-walk-${hero.facing}`;

    if (hero.isMoving) {
      if (this.sprite.anims.currentAnim?.key !== walkKey) {
        this.sprite.play(walkKey);
      }
    } else {
      this.sprite.stop();
      this.sprite.setTexture(`hero-idle-${hero.facing}`);
    }
  }
}
