import Phaser from 'phaser';

/** Пустая сцена: только тёмный холст. */
export class EmptyScene extends Phaser.Scene {
  constructor() {
    super({ key: 'EmptyScene' });
  }

  create(): void {
    this.cameras.main.setBackgroundColor('#151719');
    this.cameras.main.centerOn(0, 0);
  }
}
