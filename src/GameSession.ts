import { FixedStepRunner } from './FixedStepRunner';
import { GameState, type Move } from './GameState';

/**
 * Шов кадра: намерение + фиксированные тики.
 * Не знает Phaser.
 */
export class GameSession {
  readonly state = new GameState();
  private readonly clock = new FixedStepRunner();

  update(deltaMs: number, move: Move): void {
    this.state.setMove(move);
    this.clock.tick(deltaMs, () => this.state.step());
  }
}
