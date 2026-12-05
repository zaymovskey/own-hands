import Phaser from "phaser";
import { BoxView } from "./BoxView";
import { GameSession } from "./GameSession";
import { Move } from "./GameState";

/**
 * Пульт и монитор: WASD, сессия, sync вью.
 */
export class EmptyScene extends Phaser.Scene {
  private wasd!: {
    W: Phaser.Input.Keyboard.Key;
    A: Phaser.Input.Keyboard.Key;
    S: Phaser.Input.Keyboard.Key;
    D: Phaser.Input.Keyboard.Key;
  };
  private session!: GameSession;
  private playerView!: BoxView;
  private wallView!: BoxView;

  constructor() {
    super({ key: "EmptyScene" });
  }

  create(): void {
    this.cameras.main.setBackgroundColor("#151719");
    this.cameras.main.centerOn(0, 0);

    this.session = new GameSession();
    this.wasd = this.input.keyboard!.addKeys("W,A,S,D") as typeof this.wasd;

    this.playerView = new BoxView(this, this.session.state.player, 0xc4c8cc);
    this.wallView = new BoxView(this, this.session.state.wall, 0x8b3a3a);
    this.syncViews();
  }

  private getMove(): Move {
    let dx = 0;
    let dy = 0;
    if (this.wasd.D.isDown) dx += 1;
    if (this.wasd.A.isDown) dx -= 1;
    if (this.wasd.S.isDown) dy += 1;
    if (this.wasd.W.isDown) dy -= 1;
    return { x: dx, y: dy };
  }

  update(_time: number, delta: number): void {
    this.session.update(delta, this.getMove());
    this.syncViews();
  }

  private syncViews(): void {
    this.playerView.sync(this.session.state.player);
    this.wallView.sync(this.session.state.wall);
  }
}
