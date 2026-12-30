import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Motion } from './motion.ts';

test('once stopped, the tilt returns to straight on and stays there', () => {
  const phone = new EventTarget(), motion = new Motion();
  Object.assign(globalThis, { addEventListener: phone.addEventListener.bind(phone), removeEventListener: phone.removeEventListener.bind(phone), screen: {} });
  const hold = (beta: number) => {
    phone.dispatchEvent(Object.assign(new Event('deviceorientation'), { beta, gamma: 0 }));
    motion.step(0.016);
  };
  motion.start();
  hold(40);
  for (let beta = 40; beta < 60; beta += 2) hold(beta);
  assert.ok(Math.abs(motion.x) > 0.05, `${motion.x}`);

  motion.stop();
  const before = Math.abs(motion.x);
  hold(80);
  assert.ok(Math.abs(motion.x) < before, 'at once');
  for (let i = 0; i < 60; i++) hold(20 + i);
  assert.ok(Math.abs(motion.x) < 0.001, `${motion.x}`);
});
