import assert from 'node:assert/strict';
import { after, beforeEach, test } from 'node:test';

import worker, { type Env, network } from '../src/index.ts';
import { nest } from '../src/lesson.ts';
import { fakeApi, fakeDb, type FakeModel } from './fakes.ts';

const ORIGIN = 'https://app.example';
const PDF = new TextEncoder().encode('%PDF-1.7 pages');
const LESSON = {
  title: 'الخلية',
  questions: [
    { text: 'س', options: ['ا', 'ب', 'ج', 'د'], answer: 2, explanation: 'ش', page: '41' },
    { text: 'خيارات مكررة', options: ['ا', 'ا', 'ج', 'د'], answer: 1, explanation: '', page: '' },
  ],
  cards: [{ front: 'و', back: 'ظ', page: '' }],
  map: [{ id: 1, parent: 0, label: 'مركز', note: '', explain: '' }, { id: 2, parent: 1, label: 'فرع', note: 'م', explain: 'توضيح' }],
};

const model = {} as FakeModel;
const api = await fakeApi(model);
after(() => api.close());

let db: ReturnType<typeof fakeDb>['db'];
let env: Env;
beforeEach(() => {
  Object.assign(model, {
    inputTokens: 40_000, outputTokens: 10_000, stop: 'end_turn', thinksTooLong: false, lesson: LESSON, fail: 0, hangUp: false, delay: 0, requests: [],
  });
  const fake = fakeDb();
  db = fake.db;
  env = {
    DB: fake.d1, ANTHROPIC_API_KEY: 'test', ANTHROPIC_BASE_URL: api.url, MODEL: 'claude-haiku-5-5', EFFORT: 'medium',
    ALLOWED_ORIGINS: ORIGIN, MONTHLY_BUDGET_USD: '2', MAX_PER_DEVICE_PER_DAY: '5', MAX_PER_ADDRESS_PER_DAY: '10',
    MAX_PER_ADDRESS_PER_MONTH: '25', PRICE_INPUT: '0.10', PRICE_OUTPUT: '0.50',
  };
});

const call = async (req: Request) => {
  const res = await worker.fetch(req, env, { waitUntil() {} } as any);
  return { status: res.status, headers: res.headers, body: (await res.json()) as any };
};

function ask({ device = 'device-0001', ip = '1.2.3.4', origin = ORIGIN, files = [PDF], text = '', options = {} as object } = {}) {
  const form = new FormData();
  form.set('device', device);
  form.set('options', JSON.stringify({ questions: true, cards: true, map: true, count: 10, pages: [41, 43], ...options }));
  for (const f of files) form.append('file', new Blob([f as BlobPart]), 'x');
  if (text) form.set('text', text);
  return call(new Request('https://w/lesson', { method: 'POST', body: form, headers: { Origin: origin, 'CF-Connecting-IP': ip } }));
}

const spent = () => (db.prepare('SELECT micro FROM spend').get() as any)?.micro ?? 0;
const turns = () => (db.prepare('SELECT COALESCE(SUM(n), 0) AS n FROM usage').get() as any).n;
const generations = () => model.requests.filter((r) => r.path === '/v1/messages');

test('makes a lesson and counts its real cost', async () => {
  const { status, body, headers } = await ask();
  assert.equal(status, 200);
  assert.equal(headers.get('Access-Control-Allow-Origin'), ORIGIN);
  assert.equal(body.title, 'الخلية');
  assert.equal(body.questions.length, 1, 'a question with repeated options is dropped');
  assert.deepEqual(body.map, { label: 'مركز', note: '', explain: '', children: [{ label: 'فرع', note: 'م', explain: 'توضيح', children: [] }] });
  // 40,000 x $0.10 + 10,000 x $0.50 per million
  assert.equal(spent(), 9000);
  assert.deepEqual({ ...(db.prepare('SELECT kind, input_tokens, output_tokens, micro, result FROM lessons').get() as any) }, {
    kind: 'pdf', input_tokens: 40_000, output_tokens: 10_000, micro: 9000, result: 'end_turn',
  });
  const sent = generations()[0].body;
  assert.equal(sent.messages[0].content[0].source.media_type, 'application/pdf');
  assert.match(sent.messages[0].content[1].text, /in this order, pages 41, 43\./);
});

test('stops at the monthly budget, before the model is called', async () => {
  env.MONTHLY_BUDGET_USD = '0.03';
  let ok = 0, refused;
  for (let i = 0; i < 6; i++) {
    const r = await ask({ device: `device-000${i}`, ip: `1.1.1.${i}` });
    if (r.status === 200) ok++;
    else refused = r;
  }
  // Each really costs 0.009 and must first fit at its dearest, 0.0162.
  assert.equal(ok, 2);
  assert.equal(refused!.body.code, 'budget');
  assert.equal(generations().length, 2);
  assert.ok(spent() <= 30_000);
  assert.equal(turns(), 2 * 3, 'a refused student does not lose a turn');
});

test('requests at the same moment cannot pass the budget together', async () => {
  env.MONTHLY_BUDGET_USD = '0.05';
  model.delay = 80;
  model.outputTokens = 24_000;
  const all = await Promise.all([...Array(12).keys()].map((i) => ask({ device: `device-00${10 + i}`, ip: `1.1.1.${i}` })));
  assert.equal(all.filter((r) => r.status === 200).length, 3);
  assert.ok(spent() <= 50_000, String(spent()));
});

test('one person cannot use everything', async () => {
  for (let i = 0; i < 5; i++) assert.equal((await ask()).status, 200);
  assert.equal((await ask()).body.code, 'person');
  // Clearing the browser gives a new device id, but the address stays.
  let more = 0;
  for (let i = 0; i < 9; i++) if ((await ask({ device: `renewed-${i}-xx` })).status === 200) more++;
  assert.equal(more, 5);
  assert.equal((await ask({ device: 'someone-else', ip: '9.9.9.9' })).status, 200);
});

test('a monthly limit per address', async () => {
  env.MAX_PER_ADDRESS_PER_MONTH = '2';
  await ask();
  await ask();
  assert.equal((await ask()).body.code, 'person');
});

test('a failed request is free, an unknown outcome is not', async () => {
  model.fail = 529;
  const failed = await ask();
  assert.equal(failed.status, 503);
  assert.equal(failed.body.code, 'busy');
  assert.equal(generations().length, 1, 'no silent retries');
  assert.equal(spent(), 0);
  assert.equal(turns(), 0);

  model.fail = 0;
  model.hangUp = true;
  assert.equal((await ask()).status, 503);
  assert.equal(spent(), 4200 + 12_000, 'the full reservation stays');
});

test('when thinking uses up the room, the lesson is written without it', async () => {
  model.thinksTooLong = true;
  const { status, body } = await ask();
  assert.equal(status, 200);
  assert.equal(body.title, 'الخلية');
  assert.deepEqual(generations().map((r) => r.body.thinking.type), ['adaptive', 'disabled']);
  // Both answers are paid for: 4,000 + 12,000 and 4,000 + 5,000.
  assert.equal(spent(), 25_000);
  assert.equal(turns(), 3, 'one lesson, one turn');
});

test('the second answer must fit the budget too', async () => {
  model.thinksTooLong = true;
  env.MONTHLY_BUDGET_USD = '0.03';
  assert.equal((await ask()).body.code, 'budget');
  assert.equal(generations().length, 1);
  assert.equal(spent(), 16_000);
});

test('a lesson that failed is paid for, but is not one of the student\'s own', async () => {
  model.stop = 'max_tokens';
  assert.equal((await ask()).body.code, 'large');
  assert.equal(generations().length, 2, 'tried twice, never more');
  model.stop = 'refusal';
  assert.equal((await ask()).body.code, 'unreadable');
  assert.equal(spent(), 27_000);
  const left = db.prepare("SELECT substr(who, 1, 1) AS who, SUM(n) AS n FROM usage GROUP BY 1 ORDER BY 1").all().map((r: any) => ({ ...r }));
  assert.deepEqual(left, [{ who: 'a', n: 4 }, { who: 'd', n: 0 }], 'the network still counts it');
});

test('refuses long prompts, which cost five times more', async () => {
  model.inputTokens = 99_000;
  const r = await ask();
  assert.equal(r.body.code, 'large');
  assert.equal(generations().length, 0);
  assert.equal(turns(), 0);
});

test('refuses other sites, bad files and empty requests before paying', async () => {
  assert.equal((await ask({ origin: 'https://evil.example' })).status, 403);
  assert.equal((await ask({ files: [new TextEncoder().encode('MZ program')] })).status, 415);
  assert.equal((await ask({ files: [PDF, PDF] })).status, 415);
  assert.equal((await ask({ files: [new Uint8Array(6_100_000).fill(37)] })).status, 413);
  assert.equal((await ask({ files: [], text: 'قصير' })).status, 400);
  assert.equal((await ask({ options: { questions: false, cards: false, map: false } })).status, 400);
  assert.equal((await ask({ device: '' })).status, 400);
  assert.equal(model.requests.length, 0);
});

test('takes photos and text', async () => {
  const jpg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
  assert.equal((await ask({ files: [jpg, jpg] })).status, 200);
  assert.deepEqual(generations()[0].body.messages[0].content.map((c: any) => c.type), ['image', 'image', 'text']);
  assert.equal((await ask({ files: [], text: 'درس '.repeat(20) })).status, 200);
});

test('never gives more than was asked for', async () => {
  const many = <T>(one: T) => Array(13).fill(one);
  model.lesson = { ...LESSON, questions: many(LESSON.questions[0]), cards: many(LESSON.cards[0]) };
  const { body } = await ask();
  assert.equal(body.questions.length, 10);
  assert.equal(body.cards.length, 10);
});

test('says so when the pages hold no lesson', async () => {
  model.lesson = { title: '', questions: [], cards: [], map: [] };
  assert.equal((await ask()).body.code, 'unreadable');
});

test('status shows what was spent, and closes when no lesson fits', async () => {
  await ask();
  const status = async () => (await call(new Request('https://w/status', { headers: { Origin: ORIGIN } }))).body;
  let s = await status();
  assert.equal(s.open, true);
  assert.equal(s.spent_usd, 0.009);
  assert.equal(s.lessons, 1);
  env.MONTHLY_BUDGET_USD = '0.015';
  s = await status();
  assert.equal(s.open, false);
});

test('a mistyped setting never switches the limit off', async () => {
  for (const bad of ['', '2$', 'NaN']) {
    env.MONTHLY_BUDGET_USD = bad;
    assert.equal((await ask()).status, 503);
  }
  assert.equal(model.requests.length, 0);
});

test('one IPv6 customer is one address', () => {
  assert.equal(network('2001:db8:1:2:aaaa::1'), network('2001:0db8:0001:0002:bbbb:1:2:3'));
  assert.notEqual(network('2001:db8:1:2::1'), network('2001:db8:1:3::1'));
  assert.equal(network('1.2.3.4'), '1.2.3.4');
});

test('map nodes with an unknown parent hang from the root', () => {
  const root = nest([{ id: 1, parent: 0, label: 'a' }, { id: 2, parent: 9, label: 'b' }, { id: 3, parent: 2, label: 'c' }])!;
  assert.equal(root.children[0].children[0].label, 'c');
  assert.equal(nest([{ id: 1, parent: 0, label: 'a' }]), null);
});
