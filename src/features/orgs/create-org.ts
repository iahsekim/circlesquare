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

export const addTeamSchema = z.object({
  orgId: z.uuid('Choose the school or club.'),
  teamName: name('team name', 120),
  sport: name('sport', 60),
});

export type AddTeamInput = z.input<typeof addTeamSchema>;

/**
 * Adds a team to a school or club the signed-in person already administers.
 * They become the new team's head coach. No new org is created.
 */
export async function createTeamInOrg(client: RpcClient, input: AddTeamInput): Promise<Result<string>> {
  const parsed = addTeamSchema.safeParse(input);
  if (!parsed.success) return fail(firstIssue(parsed.error));

  const { data, error } = await client.rpc('create_team_in_org', {
    p_org_id: parsed.data.orgId,
    p_team_name: parsed.data.teamName,
    p_sport: parsed.data.sport,
  });
  if (error) return fail('We could not create the team. Try again in a moment.');

  const created = z.uuid().safeParse(data);
  if (!created.success) return fail('The team was not created. Try again in a moment.');
  return ok(created.data);
}

const adminRowsSchema = z.array(z.object({ org_id: z.uuid() }));
const orgRowsSchema = z.array(z.object({ id: z.uuid(), name: z.string() }));

export type AdminOrg = { id: string; name: string };

type QueryClient = Pick<SupabaseClient, 'from'>;

/** The live schools and clubs this person is an admin of, by name. */
export async function listMyAdminOrgs(client: QueryClient, userId: string): Promise<Result<AdminOrg[]>> {
  const problem = 'We could not load your schools and clubs. Try again in a moment.';

  const admins = await client.from('org_admins').select('org_id').eq('profile_id', userId).is('deleted_at', null);
  if (admins.error) return fail(problem);
  const adminRows = adminRowsSchema.safeParse(admins.data);
  if (!adminRows.success) return fail(problem);
  if (adminRows.data.length === 0) return ok([]);

  const orgs = await client
    .from('orgs')
    .select('id, name')
    .in('id', adminRows.data.map((row) => row.org_id))
    .is('deleted_at', null)
    .order('name');
  if (orgs.error) return fail(problem);
  const orgRows = orgRowsSchema.safeParse(orgs.data);
  if (!orgRows.success) return fail(problem);
  return ok(orgRows.data);
}
