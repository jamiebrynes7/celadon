import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Catch, SCRIPTS, type Beat, type Moment } from './catch.ts';

const DT = 1 / 60;

/** Lets time pass, and returns the beats and what it looked like on the way. */
function run(ball: Catch, seconds: number) {
  const beats: Beat[] = [], moments: Moment[] = [];
  for (let i = 0; i < Math.round(seconds / DT) && !ball.isOver; i++) {
    beats.push(...ball.step(DT));
    moments.push(ball.moment);
  }
  return { beats, moments };
}

const WHOLE: Beat[] = ['open', 'shut', 'wobble', 'wobble', 'wobble', 'click', 'burst'];

test('a pack is caught with three wobbles, in a bit over three seconds', () => {
  const ball = new Catch('catch', false);
  ball.answer();
  const { beats, moments } = run(ball, 10);
  assert.deepEqual(beats, WHOLE);
  assert.ok(ball.isOver);
  const seconds = moments.length * DT;
  assert.ok(seconds > 3 && seconds < 3.6, `it takes ${seconds} seconds`);
});

test('a slow frame loses no beat', () => {
  const ball = new Catch('catch', false);
  ball.answer();
  assert.deepEqual(ball.step(60), WHOLE);
});

test('it takes as long as the pack takes to get there', () => {
  const ball = new Catch('catch', false, 0.5);
  assert.deepEqual(run(ball, 0.45).beats, []);
  assert.ok(ball.isFlying);
  assert.deepEqual(run(ball, 0.1).beats, ['open']);
});

test('the pack has gone into the ball by the time the halves are shut, and never comes out as a pack again', () => {
  for (const isCalm of [false, true]) {
    const ball = new Catch('catch', isCalm);
    ball.answer();
    const { moments } = run(ball, 10), shut = moments.findIndex((m) => m.isInside);
    assert.ok(shut > 0);
    assert.equal(moments[shut].drop, 1);
    assert.equal(moments[shut].glow, 1);
    assert.ok(moments.slice(shut).every((m) => m.isInside));
  }
});

test('the ball stays shut and glows until the server has answered', () => {
  for (const isCalm of [false, true]) {
    const ball = new Catch('catch', isCalm);
    assert.ok(!run(ball, 20).beats.includes('burst'));
    const { open, isInside, button, cover } = ball.moment;
    assert.ok(open < 0.01 && isInside && button > 0.2 && cover === 0);
    ball.answer();
    assert.ok(run(ball, 2).beats.includes('burst'));
    assert.ok(ball.isOver);
  }
});

test('a torn pack is not caught again, but waits for the server too', () => {
  for (const isCalm of [false, true]) {
    const ball = new Catch('carryOn', isCalm);
    const { beats, moments } = run(ball, 5);
    assert.deepEqual(beats, ['open']);
    assert.ok(moments.every(({ drop, isInside, cover }) => drop === 0 && !isInside && cover === 0));
    ball.answer();
    assert.deepEqual(run(ball, 0.5).beats, []);
    assert.ok(ball.isOver);
  }
});

test('a tap during the wobbles goes straight on to the burst', () => {
  const ball = new Catch('catch', false);
  ball.answer();
  run(ball, SCRIPTS.catch.wobbles[0] + 0.1);
  ball.skip();
  const { beats, moments } = run(ball, 5);
  assert.deepEqual(beats, ['burst']);
  assert.ok(moments.length * DT < 1.1);
});

test('a tap before the halves are shut, or during the burst, changes nothing', () => {
  for (const at of [0.3, SCRIPTS.catch.swell[1] + 0.05]) {
    const tapped = new Catch('catch', false), other = new Catch('catch', false);
    for (const ball of [tapped, other]) {
      ball.answer();
      run(ball, at);
    }
    tapped.skip();
    assert.deepEqual(tapped.moment, other.moment);
  }
});

test('a tap before the server has answered only skips to the waiting', () => {
  const ball = new Catch('catch', false);
  run(ball, 1.2);
  ball.skip();
  assert.deepEqual(run(ball, 10).beats, []);
  assert.ok(ball.moment.isInside);
  ball.answer();
  assert.ok(run(ball, 2).beats.includes('burst'));
});

test('if the server says no, the ball opens and lets the pack out', () => {
  for (const at of [0.1, 0.5, 1.2, 5]) {
    const ball = new Catch('catch', false);
    run(ball, at);
    assert.ok(!ball.isLetOut);
    ball.refuse();
    ball.skip();
    const { beats } = run(ball, 0.3), { open, drop, glow, isInside, wobble, cover } = ball.moment;
    assert.deepEqual(beats, []);
    assert.ok(ball.isLetOut && !ball.isOver);
    assert.ok(open > 0.3 && !isInside, `it opens at ${at}`);
    assert.ok([drop, glow, wobble, cover].every((x) => Math.abs(x) < 1e-6));
  }
});

test('with less motion nothing wobbles or clicks', () => {
  const ball = new Catch('catch', true);
  ball.answer();
  const { beats, moments } = run(ball, 10);
  assert.deepEqual(beats, ['open', 'shut', 'burst']);
  assert.ok(moments.every((m) => m.wobble === 0 && m.open <= 1.25));
});
