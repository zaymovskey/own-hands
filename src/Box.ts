import type { Obb } from './collision';

/** Прямоугольник в мире (только данные, без Phaser). */
export class Box {
  x: number;
  y: number;
  readonly halfWidth: number;
  readonly halfHeight: number;
  angle: number;

  constructor(
    x: number,
    y: number,
    halfWidth: number,
    halfHeight: number,
    angle = 0,
  ) {
    this.x = x;
    this.y = y;
    this.halfWidth = halfWidth;
    this.halfHeight = halfHeight;
    this.angle = angle;
  }

  toObb(): Obb {
    return {
      x: this.x,
      y: this.y,
      halfWidth: this.halfWidth,
      halfHeight: this.halfHeight,
      angle: this.angle,
    };
  }
}
