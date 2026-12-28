import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { DatabaseSync } from 'node:sqlite';

/** D1 on top of node's SQLite, with the real migrations. */
export function fakeDb() {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(new URL('../migrations/0001_init.sql', import.meta.url), 'utf8'));
  const prepare = (sql: string, args: any[] = []): any => ({
    bind: (...a: any[]) => prepare(sql, a),
    first: async () => db.prepare(sql).get(...args) ?? null,
    run: async () => db.prepare(sql).run(...args),
  });
  return { db, d1: { prepare } as unknown as D1Database };
}

export interface FakeModel {
  inputTokens: number;
  outputTokens: number;
  stop: string;
  /** Run out of room whenever thinking is on. */
  thinksTooLong: boolean;
  lesson: unknown;
  /** Answer the generation request with this status instead. */
  fail: number;
  /** Drop the connection instead of answering. */
  hangUp: boolean;
  delay: number;
  requests: { path: string; body: any }[];
}

/** Speaks enough of the Messages API for the real SDK to talk to it. */
export async function fakeApi(model: FakeModel) {
  const server = createServer((req, res) => {
    let raw = '';
    req.on('data', (d) => (raw += d));
    req.on('end', async () => {
      const path = req.url!.split('?')[0];
      const body = JSON.parse(raw);
      model.requests.push({ path, body });
      const cut = model.thinksTooLong && body.thinking?.type !== 'disabled';
      if (path.endsWith('/count_tokens')) {
        res.setHeader('Content-Type', 'application/json');
        return res.end(JSON.stringify({ input_tokens: model.inputTokens }));
      }
      if (model.delay) await new Promise((r) => setTimeout(r, model.delay));
      if (model.hangUp) return req.socket.destroy();
      if (model.fail) {
        res.writeHead(model.fail, { 'Content-Type': 'application/json' });
        return res.end(JSON.stringify({ type: 'error', error: { type: 'api_error', message: 'no' } }));
      }
      res.setHeader('Content-Type', 'text/event-stream');
      const send = (e: any) => res.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
      send({
        type: 'message_start',
        message: {
          id: 'msg_1', type: 'message', role: 'assistant', model: 'm', content: [], stop_reason: null, stop_sequence: null,
          usage: { input_tokens: model.inputTokens, output_tokens: 1 },
        },
      });
      send({ type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
      send({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: JSON.stringify(model.lesson) } });
      send({ type: 'content_block_stop', index: 0 });
      send({ type: 'message_delta', delta: { stop_reason: cut ? 'max_tokens' : model.stop, stop_sequence: null }, usage: { output_tokens: cut ? body.max_tokens : model.outputTokens } });
      send({ type: 'message_stop' });
      res.end();
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  return { url: `http://127.0.0.1:${(server.address() as AddressInfo).port}`, close: () => server.close() };
}
