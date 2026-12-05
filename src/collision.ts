/**
 * Пересечение двух повёрнутых прямоугольников (OBB) через SAT.
 */
export interface Obb {
  readonly x: number;
  readonly y: number;
  /** Половина ширины вдоль локальной оси X. */
  readonly halfWidth: number;
  /** Половина высоты вдоль локальной оси Y. */
  readonly halfHeight: number;
  /** Поворот в радианах. */
  readonly angle: number;
}

interface Axis {
  readonly x: number;
  readonly y: number;
}

function axesOf(box: Obb): [Axis, Axis] {
  const c = Math.cos(box.angle);
  const s = Math.sin(box.angle);
  return [
    { x: c, y: s },
    { x: -s, y: c },
  ];
}

function project(box: Obb, axis: Axis): { min: number; max: number } {
  const [axisX, axisY] = axesOf(box);
  const center = box.x * axis.x + box.y * axis.y;
  const radius =
    Math.abs(axisX.x * axis.x + axisX.y * axis.y) * box.halfWidth +
    Math.abs(axisY.x * axis.x + axisY.y * axis.y) * box.halfHeight;
  return { min: center - radius, max: center + radius };
}

function rangesOverlap(
  a: { min: number; max: number },
  b: { min: number; max: number },
): boolean {
  return a.max >= b.min && b.max >= a.min;
}

/** true, если два OBB пересекаются. */
export function obbIntersects(a: Obb, b: Obb): boolean {
  const axes = [...axesOf(a), ...axesOf(b)];
  for (const axis of axes) {
    if (!rangesOverlap(project(a, axis), project(b, axis))) {
      return false;
    }
  }
  return true;
}
