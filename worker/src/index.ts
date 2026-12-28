// The study app's server. It keeps the API key off students' devices and keeps
// spending under the monthly budget. It stores counts and costs only, never the
// material, the lesson or a plain address.
//
//   GET  /status   ->  {open, month, budget_usd, spent_usd, lessons}
//   POST /lesson   form: device, options (JSON), and file[] or text  ->  the lesson

import Anthropic from '@anthropic-ai/sdk';
import type { Message, MessageStreamParams } from '@anthropic-ai/sdk/resources/messages/messages';

import {
  type BudgetEnv,
  capMicro,
  costMicro,
  giveDayBack,
  giveTurnBack,
  logLesson,
  monthOf,
  reserve,
  settle,
  spentMicro,
  takeTurn,
} from './budget.ts';
import { ApiError } from './errors.ts';
import { askFor, MAX_FILE_BYTES, readMaterial, readOptions, schemaFor, SYSTEM, toLesson } from './lesson.ts';

export interface Env extends BudgetEnv {
  ANTHROPIC_API_KEY: string;
  /** Only for local tests against a mock server. */
  ANTHROPIC_BASE_URL?: string;
  MODEL: string;
  EFFORT: 'low' | 'medium' | 'high';
  ALLOWED_ORIGINS: string;
}

/** Above 100K tokens the price is five times higher. Counting is an estimate, so stop earlier. */
const MAX_INPUT_TOKENS = 90_000;
const COUNT_MARGIN = 1.05;
/** Thinking and the lesson together. The longest lesson alone needs about half of it. */
const MAX_OUTPUT_TOKENS = 24_000;

const BUDGET_USED = 'انتهى رصيد الدروس لهذا الشهر. تستطيع إنشاء دروس جديدة من أول الشهر القادم.';
const BUSY = 'الخدمة مشغولة الآن. حاول بعد قليل';

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const origin = req.headers.get('Origin') ?? '';
    const allowed = env.ALLOWED_ORIGINS.split(',').map((s) => s.trim()).includes(origin);
    const headers: Record<string, string> = { Vary: 'Origin' };
    if (allowed) {
      headers['Access-Control-Allow-Origin'] = origin;
      headers['Access-Control-Allow-Methods'] = 'GET, POST';
    }
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    const { pathname } = new URL(req.url);
    try {
      if (req.method === 'GET' && pathname === '/status') return Response.json(await status(env), { headers });
      if (req.method === 'POST' && pathname === '/lesson') {
        if (!allowed) throw new ApiError(403, 'input', 'غير مسموح');
        // Kept alive if the student leaves, so that the cost is still counted.
        const work = lesson(req, env);
        ctx.waitUntil(work.catch(() => {}));
        return Response.json(await work, { headers });
      }
      throw new ApiError(404, 'input', 'Not found');
    } catch (e) {
      if (e instanceof ApiError) return Response.json({ error: e.message, code: e.code }, { status: e.status, headers });
      console.error('lesson', e instanceof Error ? `${e.name}: ${e.message}` : e);
      return Response.json({ error: BUSY, code: 'busy' }, { status: 503, headers });
    }
  },
};

async function status(env: Env) {
  const month = monthOf(new Date());
  const [spent, row] = await Promise.all([
    spentMicro(env, month),
    env.DB.prepare('SELECT COUNT(*) AS n FROM lessons WHERE at >= ?').bind(month).first<{ n: number }>(),
  ]);
  const cap = capMicro(env);
  return {
    // The dearest request must still fit.
    open: Boolean(env.ANTHROPIC_API_KEY) && spent + costMicro(env, 0, MAX_OUTPUT_TOKENS) < cap,
    month,
    budget_usd: cap / 1e6,
    spent_usd: spent / 1e6,
    lessons: row?.n ?? 0,
  };
}

/** One name per network: an IPv6 customer owns a whole /64. */
export function network(ip: string): string {
  if (!ip.includes(':')) return ip;
  const [head, tail = ''] = ip.split('::');
  const left = head ? head.split(':') : [], right = tail ? tail.split(':') : [];
  const groups = ip.includes('::') ? [...left, ...Array(Math.max(0, 8 - left.length - right.length)).fill('0'), ...right] : left;
  return groups.slice(0, 4).map((g) => g.toLowerCase().replace(/^0+(?=.)/, '')).join(':');
}

async function hashed(text: string, env: Env): Promise<string> {
  // The key is only a secret salt here: without it, addresses could be guessed back.
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${env.ANTHROPIC_API_KEY}|${text}`));
  return Buffer.from(digest).toString('hex').slice(0, 32);
}

async function lesson(req: Request, env: Env) {
  if (Number(req.headers.get('Content-Length') ?? 0) > MAX_FILE_BYTES + 500_000) {
    throw new ApiError(413, 'large', 'الملف كبير. اختر صفحات أقل');
  }
  const form = await req.formData().catch(() => {
    throw new ApiError(400, 'input', 'الطلب غير صالح');
  });
  const device = String(form.get('device') ?? '');
  if (!/^[\w-]{8,64}$/.test(device)) throw new ApiError(400, 'input', 'الطلب غير صالح');
  const options = readOptions(form.get('options'));
  const files: Uint8Array[] = [];
  for (const f of form.getAll('file') as unknown[]) if (f instanceof File) files.push(new Uint8Array(await f.arrayBuffer()));
  const { kind, content } = readMaterial(files, String(form.get('text') ?? ''));

  const now = new Date(), month = monthOf(now);
  // Do not let anyone wait for an upload to be read when nothing is left.
  if ((await spentMicro(env, month)) >= capMicro(env)) throw new ApiError(429, 'budget', BUDGET_USED);
  const address = await hashed(network(req.headers.get('CF-Connecting-IP') ?? ''), env);
  const turn = await takeTurn(env, device, address, now);

  const client = new Anthropic({
    apiKey: env.ANTHROPIC_API_KEY,
    ...(env.ANTHROPIC_BASE_URL && { baseURL: env.ANTHROPIC_BASE_URL }),
    // A silent second attempt could be billed twice and pass the reservation.
    maxRetries: 0,
    timeout: 5 * 60_000,
  });
  const ask = {
    model: env.MODEL,
    system: SYSTEM,
    messages: [{ role: 'user' as const, content: [...content, { type: 'text' as const, text: askFor(options, kind) }] }],
    output_config: { effort: env.EFFORT, format: { type: 'json_schema' as const, schema: schemaFor(options) } },
  };

  let worst = 0, paid = false;
  try {
    const { input_tokens } = await client.messages.countTokens(ask);
    const most = Math.ceil(input_tokens * COUNT_MARGIN);
    if (most > MAX_INPUT_TOKENS) throw new ApiError(413, 'large', 'هذه الصفحات كثيرة على درس واحد. اختر صفحات أقل');
    worst = costMicro(env, most, MAX_OUTPUT_TOKENS);
    if (!(await reserve(env, month, worst))) throw new ApiError(429, 'budget', BUDGET_USED);
  } catch (e) {
    await giveTurnBack(env, turn);
    if (e instanceof Anthropic.APIError && e.status === 400) {
      console.error('count', e.message);
      throw new ApiError(422, 'unreadable', 'تعذّرت قراءة هذا الملف. جرّب ملفاً آخر');
    }
    throw e;
  }

  /** One paid answer. Its reservation must have been made. */
  const write = async (thinking: 'adaptive' | 'disabled') => {
    const params: MessageStreamParams = { ...ask, max_tokens: MAX_OUTPUT_TOKENS, thinking: { type: thinking } };
    // Streamed only to keep the connection alive while a long lesson is written.
    const reply = await client.messages.stream(params).finalMessage().catch(async (e) => {
      // An answer with an error status is not billed. With no answer at all we
      // cannot know, so the reservation stays.
      if (e instanceof Anthropic.APIError && typeof e.status === 'number') await settle(env, month, worst, 0);
      throw e;
    });
    const { input_tokens, output_tokens, output_tokens_details } = reply.usage;
    const micro = costMicro(env, input_tokens, output_tokens);
    await settle(env, month, worst, micro);
    paid = true;
    const result = thinking === 'disabled' ? `${reply.stop_reason}, no thinking` : String(reply.stop_reason);
    await logLesson(env, { at: now, kind, input: input_tokens, output: output_tokens, micro, result });
    console.log('lesson', result, 'output', output_tokens, 'thinking', output_tokens_details?.thinking_tokens);
    return reply;
  };

  try {
    let reply = await write('adaptive');
    // Dense pages, such as a bank of hundreds of questions, can use up all the
    // room on thinking. Without thinking the room is for the lesson alone.
    if (reply.stop_reason === 'max_tokens') {
      if (!(await reserve(env, month, worst))) throw new ApiError(429, 'budget', BUDGET_USED);
      reply = await write('disabled');
    }
    return lessonIn(reply, options.count);
  } catch (e) {
    // The student got nothing, so it is not one of their lessons for today. The
    // network's count stays: failures cost money too, and nobody may repeat them
    // without end.
    if (e instanceof Anthropic.APIError && typeof e.status === 'number' && !paid) await giveTurnBack(env, turn);
    else await giveDayBack(env, turn);
    throw e;
  }
}

function lessonIn(reply: Message, count: number) {
  if (reply.stop_reason === 'max_tokens') throw new ApiError(422, 'large', 'الدرس أطول مما يمكن إعداده مرة واحدة. اختر صفحات أقل');
  if (reply.stop_reason !== 'end_turn') throw new ApiError(422, 'unreadable', 'لم يستطع الذكاء الاصطناعي إعداد هذا الدرس. جرّب صفحات أخرى');
  const text = reply.content.flatMap((b) => (b.type === 'text' ? [b.text] : [])).join('');
  return toLesson(JSON.parse(text), count);
}
