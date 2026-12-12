import { Box } from "./Box";
import { obbIntersects } from "./collision";
import { facingFromMove, Hero } from "./Hero";
import { normalize2d } from "./normalize2d";

export interface Move {
  x: number;
  y: number;
  sprint: boolean;
}

/** Правила мира без Phaser и без копилки времени. */
export class GameState {
  readonly player = new Hero(0, 0, 40, 40);
  readonly wall = new Box(200, 0, 50, 50);

  private move: Move = { x: 0, y: 0, sprint: false };
  private readonly stepSeconds = 1 / 60;

  setMove(move: Move): void {
    this.move = move;
  }
  setinCombat(): void {
    this.player.inCombat = !this.player.inCombat;
  }

  step(): void {
    // После WASD+normalize: только (0,0), оси ±1 и диагонали ±√2/2 ≈ ±0.707.
    const dir = normalize2d(this.move.x, this.move.y);

    this.player.isMoving = this.move.x !== 0 || this.move.y !== 0;
    this.player.isSprinting = this.move.sprint && this.player.isMoving;

    if (this.player.isMoving) {
      this.player.facing = facingFromMove(this.move.x, this.move.y);
    }

    const speed = this.player.isSprinting
      ? this.player.runSpeed
      : this.player.walkSpeed;

    const prevX = this.player.x;
    const prevY = this.player.y;
    const moveX = dir.x * speed * this.stepSeconds;
    const moveY = dir.y * speed * this.stepSeconds;

    this.player.x = prevX + moveX;
    if (obbIntersects(this.player.toObb(), this.wall.toObb())) {
      this.player.x = prevX;
    }

    this.player.y = prevY + moveY;
    if (obbIntersects(this.player.toObb(), this.wall.toObb())) {
      this.player.y = prevY;
    }
  }
}
