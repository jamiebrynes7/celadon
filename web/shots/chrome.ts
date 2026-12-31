import { spawn } from 'node:child_process';
import { accessSync, constants, mkdtempSync, rmSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { delimiter, join } from 'node:path';
import type { Readable, Writable } from 'node:stream';

type Answer = { id?: number; method?: string; params?: any; result?: any; error?: { message: string }; sessionId?: string };

/** Where Chrome is, or CHROME_PATH if that is set. */
export function findChrome(env: NodeJS.ProcessEnv = process.env, platform: string = process.platform) {
  const isThere = (path: string) => {
    try {
      accessSync(path, constants.X_OK);
      return true;
    } catch {
      return false;
    }
  };
  if (env.CHROME_PATH) {
    if (!isThere(env.CHROME_PATH)) throw new Error(`CHROME_PATH is ${env.CHROME_PATH}, which can't be run`);
    return env.CHROME_PATH;
  }
  const places = platform === 'darwin'
    ? ['/Applications', join(homedir(), 'Applications')].flatMap((dir) => ['Google Chrome', 'Chromium'].map((name) => `${dir}/${name}.app/Contents/MacOS/${name}`))
    : (env.PATH ?? '').split(delimiter).filter(Boolean).flatMap((dir) => ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser'].map((name) => join(dir, name)));
  const found = places.find(isThere);
  if (!found) throw new Error('Chrome isn’t installed where it usually is. Name it with CHROME_PATH');
  return found;
}

/** Chrome didn't answer, as when a page is stuck in a loop. */
class SilenceError extends Error {}

/** Commands to one tab, and what it reports. */
export type Tab = {
  /** Why it can't be used any more: it crashed, or stopped answering. */
  readonly broken?: Error;
  send(method: string, params?: object): Promise<any>;
  on(listener: (method: string, params: any) => void): void;
  close(): Promise<void>;
};

/** How long Chrome may take for a command, in milliseconds. */
const PATIENCE = 20_000;

/**
 * A headless Chrome with a profile of its own. It's driven over a pipe rather than a port, so nothing else can reach it, and
 * it ends along with this process, even if that is killed.
 */
export class Chrome {
  private process;
  private profile = mkdtempSync(join(tmpdir(), 'celadon-shots-'));
  private exited: Promise<void>;
  private lastId = 0;
  private waiting = new Map<number, { done: (result: any) => void; fail: (error: Error) => void; isLate: NodeJS.Timeout }>();
  private listeners = new Map<string, (method: string, params: any) => void>();
  /** Why it can't be used any more. */
  private over?: Error;
  /** The end of what it wrote to its log. */
  private log = '';
  private patience: number;

  constructor(path: string, { hasWebGL, patience = PATIENCE }: { hasWebGL: boolean; patience?: number }) {
    this.patience = patience;
    const graphics = !hasWebGL ? ['--disable-3d-apis', '--disable-gpu']
      : process.platform === 'darwin' ? ['--use-angle=metal', '--enable-gpu'] : ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'];
    this.process = spawn(path, [
      '--headless=new', '--remote-debugging-pipe', `--user-data-dir=${this.profile}`, '--no-first-run', '--no-default-browser-check',
      '--hide-scrollbars', '--mute-audio', '--disable-background-networking', '--disable-component-update',
      // The demo is all that it can reach.
      '--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1', ...graphics, 'about:blank',
    ], { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'], detached: true });
    const end = (error: Error) => {
      this.over ??= error;
      for (const id of [...this.waiting.keys()]) this.settle(id)!.fail(error);
    };
    this.exited = new Promise((done) => {
      this.process.on('exit', () => {
        try {
          // Its helpers have its process group. One with a page that is stuck would go on for many seconds.
          process.kill(-this.process.pid!, 'SIGKILL');
        } catch {
          // They have all ended.
        }
        // On a Mac, Chrome also starts its updater, which isn't in the group and would keep the log open.
        setTimeout(() => this.process.stderr!.destroy(), 500).unref();
      });
      // Not 'exit', which may come before the end of its log.
      this.process.on('close', (code, signal) => {
        end(new Error(`Chrome has ended with ${signal ?? `code ${code}`}. ${this.log.trim()}`.trim()));
        done();
      });
      this.process.on('error', (error) => {
        end(new Error(`Chrome didn’t start: ${error.message}`));
        done();
      });
    });
    this.process.stderr!.on('data', (data) => { this.log = (this.log + data).slice(-1500); });
    this.commands.on('error', () => {});
    this.listen(this.process.stdio[4] as Readable);
  }

  private get commands() {
    return this.process.stdio[3] as Writable;
  }

  /** Every message ends with a zero byte. */
  private listen(answers: Readable) {
    let rest: Buffer[] = [];
    answers.on('data', (data: Buffer) => {
      let from = 0;
      for (let end = data.indexOf(0); end >= 0; end = data.indexOf(0, from)) {
        const message = Buffer.concat([...rest, data.subarray(from, end)]);
        rest = [];
        from = end + 1;
        this.hear(JSON.parse(message.toString()));
      }
      rest.push(data.subarray(from));
    });
  }

  private hear({ id, method, params, result, error, sessionId }: Answer) {
    if (id === undefined) return void (sessionId && this.listeners.get(sessionId)?.(method!, params));
    const waiting = this.settle(id);
    if (error) waiting?.fail(new Error(error.message));
    else waiting?.done(result);
  }

  /** Takes a command off the list of those that wait for their answer. */
  private settle(id: number) {
    const waiting = this.waiting.get(id);
    clearTimeout(waiting?.isLate);
    this.waiting.delete(id);
    return waiting;
  }

  private send(method: string, params: object = {}, sessionId?: string) {
    if (this.over) return Promise.reject(this.over);
    return new Promise<any>((done, fail) => {
      const id = ++this.lastId, isLate = setTimeout(() => this.settle(id)?.fail(new SilenceError(`Chrome didn’t answer ${method} within ${this.patience / 1000} s`)), this.patience);
      this.waiting.set(id, { done, fail, isLate });
      this.commands.write(`${JSON.stringify({ id, method, params, sessionId })}\0`);
    });
  }

  /** A tab that shares nothing with the ones before it, as in a private window. */
  async open(): Promise<Tab> {
    const { browserContextId } = await this.send('Target.createBrowserContext');
    const { targetId } = await this.send('Target.createTarget', { url: 'about:blank', browserContextId });
    const { sessionId } = await this.send('Target.attachToTarget', { targetId, flatten: true });
    let broken: Error | undefined, report = (_: string, __: any) => {}, crash = (_: Error) => {};
    const crashed = new Promise<never>((_, fail) => { crash = fail; });
    crashed.catch(() => {});
    this.listeners.set(sessionId, (method, params) => {
      if (method === 'Inspector.targetCrashed') crash(broken ??= new Error('the page crashed'));
      report(method, params);
    });
    await this.send('Inspector.enable', {}, sessionId);
    return {
      get broken() {
        return broken;
      },
      send: async (method, params) => {
        if (broken) throw broken;
        try {
          return await Promise.race([this.send(method, params, sessionId), crashed]);
        } catch (error) {
          if (error instanceof SilenceError) broken ??= error;
          throw error;
        }
      },
      on: (listener) => { report = listener; },
      close: async () => {
        this.listeners.delete(sessionId);
        await this.send('Target.disposeBrowserContext', { browserContextId });
      },
    };
  }

  async stop() {
    this.process.kill();
    const isStuck = setTimeout(() => this.process.kill('SIGKILL'), 3000);
    await this.exited;
    clearTimeout(isStuck);
    // Its helpers may still write for a moment.
    rmSync(this.profile, { recursive: true, force: true, maxRetries: 20, retryDelay: 100 });
  }
}
