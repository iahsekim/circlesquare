import type { SupabaseClient } from '@supabase/supabase-js';
import { z } from 'zod';

import { fail, ok, type Result } from '@/lib/result';

/**
 * Age rules. Minimum age is 13; adulthood starts on the 18th birthday.
 * The database applies the same rules in private.age_status, and it is the
 * database that decides. This module exists so the app can stop a child
 * before asking for any personal information.
 *
 * Dates are compared as calendar dates in UTC, the same as the database.
 */
export const MINIMUM_AGE = 13;
export const ADULT_AGE = 18;

export type AgeBand = 'under_13' | 'minor' | 'adult';
export type AgeStatus = AgeBand | 'unknown';

export type CalendarDate = { year: number; month: number; day: number };

/** Today's date in UTC. */
export function utcToday(now: Date = new Date()): CalendarDate {
  return { year: now.getUTCFullYear(), month: now.getUTCMonth() + 1, day: now.getUTCDate() };
}

/** Whole years between a birth date and today. */
export function yearsOld(birth: CalendarDate, today: CalendarDate): number {
  const hadBirthdayThisYear =
    today.month > birth.month || (today.month === birth.month && today.day >= birth.day);
  return today.year - birth.year - (hadBirthdayThisYear ? 0 : 1);
}

export function ageBand(birth: CalendarDate, today: CalendarDate): AgeBand {
  const years = yearsOld(birth, today);
  if (years < MINIMUM_AGE) return 'under_13';
  if (years < ADULT_AGE) return 'minor';
  return 'adult';
}

/** The form the database expects: YYYY-MM-DD. */
export function toIsoDate(date: CalendarDate): string {
  const pad = (value: number, width: number) => String(value).padStart(width, '0');
  return `${pad(date.year, 4)}-${pad(date.month, 2)}-${pad(date.day, 2)}`;
}

/**
 * Reads a birth date typed as MM/DD/YYYY. Rejects dates that do not exist
 * (February 30), dates in the future, and dates before 1900.
 */
export function parseBirthDate(input: string, today: CalendarDate): Result<CalendarDate> {
  const match = /^(\d{1,2})\s*[/.-]\s*(\d{1,2})\s*[/.-]\s*(\d{4})$/.exec(input.trim());
  if (!match) return fail('Enter your date of birth as month, day and year. For example 04/09/2010.');

  const month = Number(match[1]);
  const day = Number(match[2]);
  const year = Number(match[3]);

  const check = new Date(Date.UTC(year, month - 1, day));
  const exists =
    check.getUTCFullYear() === year && check.getUTCMonth() === month - 1 && check.getUTCDate() === day;
  if (!exists) return fail('That date does not exist. Check the month and day.');
  if (year < 1900) return fail('Check the year of your date of birth.');

  const date = { year, month, day };
  if (toIsoDate(date) > toIsoDate(today)) return fail('A date of birth cannot be in the future.');
  return ok(date);
}

const statusSchema = z.enum(['unknown', 'under_13', 'minor', 'adult']);

type RpcClient = Pick<SupabaseClient, 'rpc'>;

/** The signed-in person's age status, as the database sees it. */
export async function fetchMyAgeStatus(client: RpcClient): Promise<Result<AgeStatus>> {
  const { data, error } = await client.rpc('my_age_status');
  if (error) return fail('We could not load your account. Try again in a moment.');
  const parsed = statusSchema.safeParse(data);
  if (!parsed.success) return fail('We could not load your account. Try again in a moment.');
  return ok(parsed.data);
}

/** Sets the signed-in person's age. It can be set once. */
export async function setMyAge(client: RpcClient, birth: CalendarDate): Promise<Result<AgeBand>> {
  const { data, error } = await client.rpc('set_my_age', { p_birth_date: toIsoDate(birth) });
  if (error) return fail('We could not save your date of birth. Try again in a moment.');
  const parsed = statusSchema.exclude(['unknown']).safeParse(data);
  if (!parsed.success) return fail('We could not save your date of birth. Try again in a moment.');
  return ok(parsed.data);
}
