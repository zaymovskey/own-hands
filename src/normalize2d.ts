/**
 * Сделать вектор длины 1 (только направление).
 * (0, 0) → (0, 0), чтобы не делить на ноль.
 */
export function normalize2d(
  x: number,
  y: number,
): { readonly x: number; readonly y: number } {
  const length = Math.hypot(x, y);
  if (length === 0) {
    return { x: 0, y: 0 };
  }
  return { x: x / length, y: y / length };
}
