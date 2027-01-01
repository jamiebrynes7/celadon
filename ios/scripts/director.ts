import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';

interface Direction {
  /** Where the app reaches the demo. */
  demo: string;
  /** Where the app reaches this computer. */
  host?: string;
  ready?(): Promise<void>;
  shoot?(step: string): void;
  /** The frames of a moment, as JSON. measure.ts says what is in it. */
  measured?(words: string): void;
  /** Starts the app, which finds its director at this address. Returns what is done once the scene is over. */
  launch(director: string, fail: (error: Error) => void): () => void | Promise<void>;
}

/** Plays one scene of App/Director.swift, which asks this for what it needs from outside. Returns once it is over. */
export async function direct({ demo, host = '127.0.0.1', ready, shoot, measured, launch }: Direction) {
  const { promise: over, resolve: finish, reject: fail } = Promise.withResolvers<void>();
  const answer = async (what: string, words: string) => {
    if (what === 'ready') await ready?.();
    else if (what === 'start') {
      const { ok, status } = await fetch(`${demo}/demo/start/${words}`);
      if (!ok) throw new Error(`the demo didn’t start ${words} (${status})`);
      return demo;
    } else if (what === 'demo') {
      const { ok, status } = await fetch(`${demo}/demo/${words}`, { method: 'POST' });
      if (!ok) throw new Error(`the demo answered ${words} with ${status}`);
    } else if (what === 'shoot') shoot?.(words);
    else if (what === 'measured') measured?.(words);
    else if (what === 'done') finish();
    else if (what === 'failed') fail(new Error(words));
    else throw new Error(`the app asked for ${what}`);
  };
  const director = createServer(async (request, response) => {
    let words = '';
    for await (const chunk of request) words += chunk;
    try {
      response.end(await answer(request.url!.slice(1), words) ?? '');
    } catch (error) {
      response.writeHead(500).end((error as Error).message);
      fail(error as Error);
    }
  });
  await new Promise<void>((done) => director.listen(0, host, done));
  const late = setTimeout(() => fail(new Error('it took more than 3 minutes')), 180_000);
  let end: ReturnType<Direction['launch']> | undefined;
  try {
    end = launch(`http://${host}:${(director.address() as AddressInfo).port}`, fail);
    await over;
  } finally {
    clearTimeout(late);
    await end?.();
    director.closeAllConnections();
    director.close();
  }
}
