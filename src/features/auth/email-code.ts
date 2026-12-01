import type { SupabaseClient } from '@supabase/supabase-js';
import { z } from 'zod';

import { fail, firstIssue, ok, type Result } from '@/lib/result';

export const emailSchema = z
  .string()
  .trim()
  .toLowerCase()
  .pipe(z.email('Enter a valid email address.').max(254, 'That email address is too long.'));

/** The sign-in code Supabase emails: digits only. */
export const codeSchema = z
  .string()
  .trim()
  .regex(/^\d{6,10}$/, 'Enter the code from the email. It is numbers only.');

type AuthClient = Pick<SupabaseClient, 'auth'>;

/** Emails a one-time sign-in code. Creates the account on first use. */
export async function requestSignInCode(client: AuthClient, email: string): Promise<Result<string>> {
  const parsed = emailSchema.safeParse(email);
  if (!parsed.success) return fail(firstIssue(parsed.error));

  const { error } = await client.auth.signInWithOtp({
    email: parsed.data,
    options: { shouldCreateUser: true },
  });
  if (error) return fail('We could not send the code. Check the address and try again.');
  return ok(parsed.data);
}

/** Exchanges the emailed code for a session. */
export async function verifySignInCode(
  client: AuthClient,
  email: string,
  code: string,
): Promise<Result<true>> {
  const parsedEmail = emailSchema.safeParse(email);
  if (!parsedEmail.success) return fail(firstIssue(parsedEmail.error));
  const parsedCode = codeSchema.safeParse(code);
  if (!parsedCode.success) return fail(firstIssue(parsedCode.error));

  const { error } = await client.auth.verifyOtp({
    email: parsedEmail.data,
    token: parsedCode.data,
    type: 'email',
  });
  if (error) return fail('That code did not work. It may have expired. Ask for a new one.');
  return ok(true);
}
