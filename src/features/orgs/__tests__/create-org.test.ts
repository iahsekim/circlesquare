import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import {
  createOrgSchema,
  createOrgWithTeam,
  createTeamInOrg,
  listMyAdminOrgs,
  ORG_KINDS,
} from '@/features/orgs/create-org';

const ORG_ID = '11111111-1111-4111-8111-111111111111';
const TEAM_ID = '22222222-2222-4222-8222-222222222222';

function fakeRpc(response: { data: unknown; error: unknown }) {
  const rpc = jest.fn(async () => response);
  const client = { rpc } as unknown as Parameters<typeof createOrgWithTeam>[0];
  return { client, rpc };
}

const valid = { orgName: ' Central High ', orgKind: 'school', teamName: ' Varsity ', sport: ' Wrestling ' } as const;

describe('createOrgSchema', () => {
  it('trims every name', () => {
    expect(createOrgSchema.parse(valid)).toEqual({
      orgName: 'Central High',
      orgKind: 'school',
      teamName: 'Varsity',
      sport: 'Wrestling',
    });
  });

  it.each([
    ['orgName', '   ', 'Enter the school or club name.'],
    ['teamName', '', 'Enter the team name.'],
    ['sport', '', 'Enter the sport.'],
    ['orgName', 'x'.repeat(121), 'The school or club name must be 120 characters or fewer.'],
    ['sport', 'x'.repeat(61), 'The sport must be 60 characters or fewer.'],
  ])('rejects a bad %s', (field, value, message) => {
    const result = createOrgSchema.safeParse({ ...valid, [field]: value });
    expect(result.success).toBe(false);
    expect(result.error?.issues[0]?.message).toBe(message);
  });

  it('rejects an unknown kind of organization', () => {
    const result = createOrgSchema.safeParse({ ...valid, orgKind: 'league' });
    expect(result.error?.issues[0]?.message).toBe('Choose what kind of organization this is.');
  });
});

describe('createOrgWithTeam', () => {
  it('calls the database function with trimmed values and returns the new ids', async () => {
    const { client, rpc } = fakeRpc({ data: [{ new_org_id: ORG_ID, new_team_id: TEAM_ID }], error: null });
    await expect(createOrgWithTeam(client, valid)).resolves.toEqual({
      ok: true,
      value: { orgId: ORG_ID, teamId: TEAM_ID },
    });
    expect(rpc).toHaveBeenCalledWith('create_org_with_team', {
      p_org_name: 'Central High',
      p_org_kind: 'school',
      p_team_name: 'Varsity',
      p_sport: 'Wrestling',
    });
  });

  it('does not call the database when the form is incomplete', async () => {
    const { client, rpc } = fakeRpc({ data: null, error: null });
    const result = await createOrgWithTeam(client, { ...valid, teamName: '' });
    expect(result).toEqual({ ok: false, message: 'Enter the team name.' });
    expect(rpc).not.toHaveBeenCalled();
  });

  it('returns a plain message when the database refuses', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'permission denied' } });
    const result = await createOrgWithTeam(client, valid);
    expect(result).toEqual({ ok: false, message: 'We could not create the team. Try again in a moment.' });
  });

  it.each([[null], [[]], [[{ new_org_id: 'not-a-uuid', new_team_id: TEAM_ID }]], [[{}, {}]]])(
    'does not report success for an unexpected reply: %j',
    async (data) => {
      const { client } = fakeRpc({ data, error: null });
      const result = await createOrgWithTeam(client, valid);
      expect(result.ok).toBe(false);
    },
  );
});

describe('createTeamInOrg', () => {
  const input = { orgId: ORG_ID, teamName: ' JV ', sport: ' Wrestling ' };

  it('adds a team to the chosen org with trimmed values', async () => {
    const { client, rpc } = fakeRpc({ data: TEAM_ID, error: null });
    await expect(createTeamInOrg(client, input)).resolves.toEqual({ ok: true, value: TEAM_ID });
    expect(rpc).toHaveBeenCalledWith('create_team_in_org', {
      p_org_id: ORG_ID,
      p_team_name: 'JV',
      p_sport: 'Wrestling',
    });
  });

  it.each([
    [{ ...input, orgId: 'nope' }, 'Choose the school or club.'],
    [{ ...input, teamName: ' ' }, 'Enter the team name.'],
    [{ ...input, sport: '' }, 'Enter the sport.'],
  ])('does not call the database for %j', async (bad, message) => {
    const { client, rpc } = fakeRpc({ data: null, error: null });
    await expect(createTeamInOrg(client, bad)).resolves.toEqual({ ok: false, message });
    expect(rpc).not.toHaveBeenCalled();
  });

  it('returns a plain message when the database refuses', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'denied' } });
    await expect(createTeamInOrg(client, input)).resolves.toEqual({
      ok: false,
      message: 'We could not create the team. Try again in a moment.',
    });
  });

  it('does not report success for an unexpected reply', async () => {
    const { client } = fakeRpc({ data: null, error: null });
    expect((await createTeamInOrg(client, input)).ok).toBe(false);
  });
});

describe('listMyAdminOrgs', () => {
  const USER = '44444444-4444-4444-8444-444444444444';
  const problem = { ok: false, message: 'We could not load your schools and clubs. Try again in a moment.' };

  function fakeFrom(admins: { data: unknown; error: unknown }, orgs: { data: unknown; error: unknown }) {
    const adminIs = jest.fn(async () => admins);
    const adminEq = jest.fn(() => ({ is: adminIs }));
    const order = jest.fn(async () => orgs);
    const orgIs = jest.fn(() => ({ order }));
    const orgIn = jest.fn(() => ({ is: orgIs }));
    const from = jest.fn((table: string) =>
      table === 'org_admins' ? { select: jest.fn(() => ({ eq: adminEq })) } : { select: jest.fn(() => ({ in: orgIn })) },
    );
    return { client: { from } as unknown as Parameters<typeof listMyAdminOrgs>[0], adminEq, adminIs, orgIn, order };
  }

  it('lists the live orgs this person administers, by name', async () => {
    const { client, adminEq, adminIs, orgIn, order } = fakeFrom(
      { data: [{ org_id: ORG_ID }], error: null },
      { data: [{ id: ORG_ID, name: 'Central High' }], error: null },
    );
    await expect(listMyAdminOrgs(client, USER)).resolves.toEqual({
      ok: true,
      value: [{ id: ORG_ID, name: 'Central High' }],
    });
    expect(adminEq).toHaveBeenCalledWith('profile_id', USER);
    expect(adminIs).toHaveBeenCalledWith('deleted_at', null);
    expect(orgIn).toHaveBeenCalledWith('id', [ORG_ID]);
    expect(order).toHaveBeenCalledWith('name');
  });

  it('returns an empty list, without a second request, for someone who administers nothing', async () => {
    const { client, orgIn } = fakeFrom({ data: [], error: null }, { data: [], error: null });
    await expect(listMyAdminOrgs(client, USER)).resolves.toEqual({ ok: true, value: [] });
    expect(orgIn).not.toHaveBeenCalled();
  });

  it.each([
    ['the admin request fails', { data: null, error: { message: 'x' } }, { data: [], error: null }],
    ['the admin reply is malformed', { data: [{ org_id: 'nope' }], error: null }, { data: [], error: null }],
    ['the org request fails', { data: [{ org_id: ORG_ID }], error: null }, { data: null, error: { message: 'x' } }],
    ['the org reply is malformed', { data: [{ org_id: ORG_ID }], error: null }, { data: [{ id: 1 }], error: null }],
  ])('returns a plain message when %s', async (_why, admins, orgs) => {
    const { client } = fakeFrom(admins, orgs);
    await expect(listMyAdminOrgs(client, USER)).resolves.toEqual(problem);
  });
});

describe('agreement with the database', () => {
  const migration = readFileSync(
    join(__dirname, '../../../../supabase/migrations/20261201000001_core_identity.sql'),
    'utf8',
  );

  it('offers exactly the kinds of organization the database accepts', () => {
    const match = /create type public\.org_kind as enum \(([^)]*)\)/.exec(migration);
    const inDatabase = (match?.[1] ?? '').split(',').map((value) => value.trim().replace(/'/g, ''));
    expect([...ORG_KINDS].sort()).toEqual(inDatabase.sort());
  });
});
