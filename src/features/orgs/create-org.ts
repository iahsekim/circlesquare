import type { SupabaseClient } from '@supabase/supabase-js';
import { z } from 'zod';

import { fail, firstIssue, ok, type Result } from '@/lib/result';

export const ORG_KINDS = ['school', 'college', 'club', 'independent'] as const;
export type OrgKind = (typeof ORG_KINDS)[number];

const name = (label: string, max: number) =>
  z
    .string()
    .trim()
    .min(1, `Enter the ${label}.`)
    .max(max, `The ${label} must be ${max} characters or fewer.`);

export const createOrgSchema = z.object({
  orgName: name('school or club name', 120),
  orgKind: z.enum(ORG_KINDS, 'Choose what kind of organization this is.'),
  teamName: name('team name', 120),
  sport: name('sport', 60),
});

export type CreateOrgInput = z.input<typeof createOrgSchema>;

// The database function returns exactly one row.
const createdSchema = z.tuple([z.object({ new_org_id: z.uuid(), new_team_id: z.uuid() })]);

export type CreatedOrg = { orgId: string; teamId: string };

type RpcClient = Pick<SupabaseClient, 'rpc'>;

/**
 * Creates an organization and its first team. The signed-in person becomes
 * the org's admin and the team's head coach. The team belongs to the org.
 */
export async function createOrgWithTeam(
  client: RpcClient,
  input: CreateOrgInput,
): Promise<Result<CreatedOrg>> {
  const parsed = createOrgSchema.safeParse(input);
  if (!parsed.success) {
    return fail(firstIssue(parsed.error));
  }

  const { data, error } = await client.rpc('create_org_with_team', {
    p_org_name: parsed.data.orgName,
    p_org_kind: parsed.data.orgKind,
    p_team_name: parsed.data.teamName,
    p_sport: parsed.data.sport,
  });
  if (error) return fail('We could not create the team. Try again in a moment.');

  const created = createdSchema.safeParse(data);
  if (!created.success) return fail('The team was not created. Try again in a moment.');

  const [row] = created.data;
  return ok({ orgId: row.new_org_id, teamId: row.new_team_id });
}
