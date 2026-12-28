// Keeps spending under the monthly budget. The most a request can cost is taken
// from the budget before the model is called, and the unused part is given back
// after, so requests running at the same time cannot pass the limit together.
// If the worker stops in between, the full amount stays taken: too little is
// spent, never too much.

import { ApiError } from './errors.ts';

export interface BudgetEnv {
  DB: D1Database;
  MONTHLY_BUDGET_USD: string;
  MAX_PER_DEVICE_PER_DAY: string;
  MAX_PER_ADDRESS_PER_DAY: string;
  MAX_PER_ADDRESS_PER_MONTH: string;
  PRICE_INPUT: string;
  PRICE_OUTPUT: string;
}

export const dayOf = (d: Date) => d.toISOString().slice(0, 10);
export const monthOf = (d: Date) => d.toISOString().slice(0, 7);

/** A setting that must be a number: a typo must not switch a limit off. */
export function setting(value: string): number {
  const n = Number(value);
  if (!value?.trim() || !Number.isFinite(n) || n < 0) throw new Error(`Bad setting: ${value}`);
  return n;
}

/** Dollars per million tokens is the same number as millionths per token. */
export const costMicro = (env: BudgetEnv, input: number, output: number) =>
  Math.ceil(input * setting(env.PRICE_INPUT) + output * setting(env.PRICE_OUTPUT));

export const capMicro = (env: BudgetEnv) => Math.floor(setting(env.MONTHLY_BUDGET_USD) * 1e6);

export async function spentMicro(env: BudgetEnv, month: string): Promise<number> {
  const row = await env.DB.prepare('SELECT micro FROM spend WHERE month = ?').bind(month).first<{ micro: number }>();
  return row?.micro ?? 0;
}

/** Takes `micro` from the month's budget, or returns false when it does not fit. */
export async function reserve(env: BudgetEnv, month: string, micro: number): Promise<boolean> {
  const cap = capMicro(env);
  if (micro > cap) return false;
  const row = await env.DB.prepare(
    `INSERT INTO spend (month, micro) VALUES (?1, ?2)
     ON CONFLICT (month) DO UPDATE SET micro = micro + ?2 WHERE micro + ?2 <= ?3
     RETURNING micro`,
  )
    .bind(month, micro, cap)
    .first();
  return row !== null;
}

/** Replaces a reservation with what was really spent. */
export async function settle(env: BudgetEnv, month: string, reserved: number, actual: number): Promise<void> {
  await env.DB.prepare('UPDATE spend SET micro = micro + ?2 WHERE month = ?1').bind(month, actual - reserved).run();
}

type Slot = { period: string; who: string };

/** Counts one lesson for this person, or throws when they reached a limit. */
export async function takeTurn(env: BudgetEnv, device: string, address: string, now: Date): Promise<Slot[]> {
  const day = dayOf(now), month = monthOf(now);
  const wanted: [Slot, number, string][] = [
    [{ period: day, who: `d:${device}` }, setting(env.MAX_PER_DEVICE_PER_DAY), 'وصلت إلى حد اليوم من الدروس الجديدة. جرّب غداً.'],
    [{ period: day, who: `a:${address}` }, setting(env.MAX_PER_ADDRESS_PER_DAY), 'وصلت شبكتك إلى حد اليوم من الدروس الجديدة. جرّب غداً.'],
    [{ period: month, who: `a:${address}` }, setting(env.MAX_PER_ADDRESS_PER_MONTH), 'وصلت شبكتك إلى حد هذا الشهر من الدروس الجديدة.'],
  ];
  const taken: Slot[] = [];
  for (const [slot, max, message] of wanted) {
    const row =
      max < 1
        ? null
        : await env.DB.prepare(
            `INSERT INTO usage (period, who, n) VALUES (?1, ?2, 1)
             ON CONFLICT (period, who) DO UPDATE SET n = n + 1 WHERE n < ?3
             RETURNING n`,
          )
            .bind(slot.period, slot.who, max)
            .first();
    if (row === null) {
      await giveTurnBack(env, taken);
      throw new ApiError(429, 'person', message);
    }
    taken.push(slot);
  }
  return taken;
}

/** For a request that cost nothing. */
export async function giveTurnBack(env: BudgetEnv, slots: Slot[]): Promise<void> {
  for (const s of slots) {
    await env.DB.prepare('UPDATE usage SET n = n - 1 WHERE period = ? AND who = ? AND n > 0').bind(s.period, s.who).run();
  }
}

/** For a request that cost money but gave the student nothing: only their own day's count. */
export const giveDayBack = (env: BudgetEnv, slots: Slot[]) =>
  giveTurnBack(env, slots.filter((s) => s.who.startsWith('d:')));

export async function logLesson(
  env: BudgetEnv,
  row: { at: Date; kind: string; input: number; output: number; micro: number; result: string },
): Promise<void> {
  await env.DB.prepare(
    'INSERT INTO lessons (at, kind, input_tokens, output_tokens, micro, result) VALUES (?, ?, ?, ?, ?, ?)',
  )
    .bind(row.at.toISOString(), row.kind, row.input, row.output, row.micro, row.result)
    .run();
}
