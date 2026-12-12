import { Obb } from "./collision";

export type Facing =
  | "south"
  | "south-east"
  | "east"
  | "north-east"
  | "north"
  | "north-west"
  | "west"
  | "south-west";

export class Hero {
  public x: number;
  public y: number;

  readonly halfWidth: number;
  readonly halfHeight: number;

  facing: Facing = "south";

  isMoving: boolean = false;
  isSprinting: boolean = false;

  inCombat: boolean = false;

  readonly walkSpeed: number = 200;
  readonly runSpeed: number = 320;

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

export function facingFromMove(dx: number, dy: number): Facing {
  // dy: -1 = W (север), +1 = S (юг)
  if (dy < 0 && dx === 0) return "north";
  if (dy < 0 && dx > 0) return "north-east";
  if (dy === 0 && dx > 0) return "east";
  if (dy > 0 && dx > 0) return "south-east";
  if (dy > 0 && dx === 0) return "south";
  if (dy > 0 && dx < 0) return "south-west";
  if (dy === 0 && dx < 0) return "west";
  return "north-west"; // dy < 0 && dx < 0
}
