import Phaser from "phaser";
import { BoxView } from "./BoxView";
import { FixedStepRunner } from "./FixedStepRunner";
import { GameState, Move } from "./GameState";
import { HeroView } from "./HeroView";

const facings = [
  "south",
  "south-east",
  "east",
  "north-east",
  "north",
  "north-west",
  "west",
  "south-west",
] as const;

/**
 * Пульт и монитор: WASD, тики, sync вью.
 */
export class EmptyScene extends Phaser.Scene {
  private wasd!: {
    W: Phaser.Input.Keyboard.Key;
    A: Phaser.Input.Keyboard.Key;
    S: Phaser.Input.Keyboard.Key;
    D: Phaser.Input.Keyboard.Key;
  };
  private shift!: Phaser.Input.Keyboard.Key;
  private combatKey!: Phaser.Input.Keyboard.Key;

  private state!: GameState;
  private clock!: FixedStepRunner;
  private playerView!: HeroView;
  private wallView!: BoxView;

  constructor() {
    super({ key: "EmptyScene" });
  }

  // Phaser сначала грузит ассеты, потом зовёт create
  preload(): void {
    for (const f of facings) {
      this.load.image(
        `hero-idle-${f}`,
        new URL(`./assets/hero-soft-peasant-fair/${f}.png`, import.meta.url)
          .href,
      );

      this.load.image(
        `hero-combat-idle-center-${f}`,
        new URL(`./assets/hero-longsword-center/${f}.png`, import.meta.url)
          .href,
      );

      for (let i = 0; i < 8; i++) {
        const frame = String(i).padStart(3, "0");
        this.load.image(
          `hero-walk-${f}-${i}`,
          new URL(
            `./assets/hero-soft-peasant-fair/walk/${f}/frame_${frame}.png`,
            import.meta.url,
          ).href,
        );

        this.load.image(
          `hero-run-${f}-${i}`,
          new URL(
            `./assets/hero-soft-peasant-fair/run/${f}/frame_${frame}.png`,
            import.meta.url,
          ).href,
        );
      }
    }
  }

  create(): void {
    for (const f of facings) {
      this.anims.create({
        key: `hero-walk-${f}`,
        frames: [0, 1, 2, 3, 4, 5, 6, 7].map((i) => ({
          key: `hero-walk-${f}-${i}`,
        })),
        frameRate: 10,
        repeat: -1,
      });

      this.anims.create({
        key: `hero-run-${f}`,
        frames: [0, 1, 2, 3, 4, 5, 6, 7].map((i) => ({
          key: `hero-run-${f}-${i}`,
        })),
        frameRate: 13,
        repeat: -1,
      });
    }

    this.cameras.main.setBackgroundColor("#151719");
    this.cameras.main.centerOn(0, 0);

    this.state = new GameState();
    this.clock = new FixedStepRunner();

    this.wasd = this.input.keyboard!.addKeys("W,A,S,D") as typeof this.wasd;
    this.shift = this.input.keyboard!.addKey("Shift");
    this.combatKey = this.input.keyboard!.addKey("F");

    this.playerView = new HeroView(this, this.state.player);
    this.wallView = new BoxView(this, this.state.wall, 0x8b3a3a);
    this.syncViews();
  }

  private getMove(): Move {
    let dx = 0;
    let dy = 0;
    if (this.wasd.D.isDown) dx += 1;
    if (this.wasd.A.isDown) dx -= 1;
    if (this.wasd.S.isDown) dy += 1;
    if (this.wasd.W.isDown) dy -= 1;
    return { x: dx, y: dy, sprint: this.shift.isDown };
  }

  update(_time: number, delta: number): void {
    this.state.setMove(this.getMove());
    if (Phaser.Input.Keyboard.JustDown(this.combatKey)) {
      this.state.setinCombat();
    }

    this.clock.tick(delta, () => this.state.step());

    this.syncViews();
  }

  private syncViews(): void {
    this.playerView.sync(this.state.player);
    this.wallView.sync(this.state.wall);
  }
}
