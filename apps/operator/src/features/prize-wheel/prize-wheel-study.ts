import {integer} from '../feasibility/study-integer.ts';

export const wheelPrizes = [
  { until: 7000, amount: 0 },
  { until: 9500, amount: 100 },
  { until: 10000, amount: 300 },
] as const;

export function estimateWheel(spins: number) {
  integer(spins, 0, 1_000_000);
  const weighted = wheelPrizes.reduce((sum, prize, index) =>
    sum + prize.amount * (prize.until - (wheelPrizes[index - 1]?.until ?? 0)), 0);
  return { expected: spins * weighted / 10000, maximum: spins * Math.max(...wheelPrizes.map(prize => prize.amount)) };
}

type Wheel = { spent: number; draws: { participant: string; prize: number }[] };

export function drawWheel(state: Wheel, participant: string, roll: number, budget: number): Wheel {
  integer(roll, 0, 9999);
  integer(budget, 0, 1_000_000);
  const id = participant.trim();
  if (!/^[a-zA-Z0-9_-]{1,64}$/.test(id)) throw new Error('أدخل معرّف مشارك تجريبيًا صالحًا');
  if (state.draws.length >= 1000) throw new Error('بلغت التجربة حد المشاركات');
  if (state.draws.some(draw => draw.participant === id)) throw new Error('شارك هذا المستخدم في الفترة الحالية');
  // Check the largest possible award before drawing so the budget cannot bias odds.
  if (budget - state.spent < estimateWheel(1).maximum) throw new Error('الميزانية المتبقية لا تغطي أكبر جائزة محتملة');
  const prize = wheelPrizes.find(tier => roll < tier.until)?.amount;
  if (prize === undefined) throw new Error('تعذر تحديد الجائزة');
  return { spent: state.spent + prize, draws: [...state.draws, { participant: id, prize }] };
}
