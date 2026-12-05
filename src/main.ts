import Phaser from 'phaser';
import { EmptyScene } from './EmptyScene';
import './style.css';

const game = new Phaser.Game({
  type: Phaser.AUTO,
  parent: 'game',
  backgroundColor: '#151719',
  scale: {
    mode: Phaser.Scale.RESIZE,
    width: window.innerWidth,
    height: window.innerHeight,
  },
  scene: [EmptyScene],
});

if (import.meta.hot) {
  import.meta.hot.dispose(() => game.destroy(true));
}
