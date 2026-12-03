import type { SupabaseClient } from '@supabase/supabase-js';
import { z } from 'zod';

import { isTeamRole, type TeamRole } from '@/features/teams/roles';
import { fail, ok, type Result } from '@/lib/result';

/** Invite codes are 12 characters, digits and A to F, shown in capitals. */
export function normalizeInviteCode(input: string): Result<string> {
  const code = input.replace(/[\s-]/g, '').toUpperCase();
  if (!/^[0-9A-F]{12}$/.test(code)) {
    return fail('Enter the 12-character code from your coach. It uses the numbers 0 to 9 and the letters A to F.');
  }
  return ok(code);
}

const previewSchema = z.array(
  z.object({ team_name: z.string(), org_name: z.string(), sport: z.string(), role: z.string().refine(isTeamRole) }),
);

export type InvitePreview = { teamName: string; orgName: string; sport: string; role: TeamRole };

type RpcClient = Pick<SupabaseClient, 'rpc'>;

const NOT_VALID = 'That invite is not valid any more. Ask your coach for a new one.';

/** Shows which team and role a code is for, before the person joins. */
export async function previewInvite(client: RpcClient, input: string): Promise<Result<InvitePreview>> {
  const code = normalizeInviteCode(input);
  if (!code.ok) return code;

  const { data, error } = await client.rpc('preview_invite', { p_code: code.value });
  if (error) return fail('We could not check that code. Try again in a moment.');

  const parsed = previewSchema.safeParse(data);
  const row = parsed.success ? parsed.data[0] : undefined;
  if (!row) return fail(NOT_VALID);
  return ok({ teamName: row.team_name, orgName: row.org_name, sport: row.sport, role: row.role as TeamRole });
}

// The database explains a refusal in a sentence written for the person.
// Only these sentences are passed through; anything else gets a general one.
const KNOWN_REFUSALS = [
  NOT_VALID,
  'Tell us your date of birth before joining a team.',
  'CircleSquare is for people 13 and older.',
  'Only adults can join as a coach, parent or photographer.',
];

/** Joins the team the code is for. */
export async function acceptInvite(client: RpcClient, input: string): Promise<Result<string>> {
  const code = normalizeInviteCode(input);
  if (!code.ok) return code;

  const { data, error } = await client.rpc('accept_invite', { p_code: code.value });
  if (error) {
    const known = KNOWN_REFUSALS.find((sentence) => error.message === sentence);
    return fail(known ?? 'We could not add you to the team. Try again in a moment.');
  }
  const parsed = z.uuid().safeParse(data);
  if (!parsed.success) return fail('We could not add you to the team. Try again in a moment.');
  return ok(parsed.data);
}
