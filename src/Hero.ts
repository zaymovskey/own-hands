import { Obb } from "./collision";

export class Hero {
  public x: number;
  public y: number;

  readonly halfWidth: number;
  readonly halfHeight: number;

  constructor(x: number, y: number, halfWidth: number, halfHeight: number) {
    this.x = x;
    this.y = y;
    this.halfWidth = halfWidth;
    this.halfHeight = halfHeight;
  }

  toObb(): Obb {
    return {
      x: this.x,
      y: this.y,
      halfWidth: this.halfWidth,
      halfHeight: this.halfHeight,
      angle: 0,
    };
  }
}
