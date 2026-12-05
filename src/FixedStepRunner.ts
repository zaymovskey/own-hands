export class FixedStepRunner {
  private accumulator = 0;
  private readonly stepSeconds = 1 / 60;
  tick(deltaMs: number, onStep: () => void): void {
    this.accumulator += deltaMs / 1000;
    while (this.accumulator >= this.stepSeconds) {
      onStep();
      this.accumulator -= this.stepSeconds;
    }
  }
}
