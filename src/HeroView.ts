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
    this.sprite.setTexture(`hero-idle-${hero.facing}`);
    this.hitbox.setPosition(hero.x, hero.y);
  }
}
