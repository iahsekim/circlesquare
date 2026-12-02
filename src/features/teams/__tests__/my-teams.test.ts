import { listMyTeams } from '@/features/teams/my-teams';

const TEAM = {
  id: '22222222-2222-4222-8222-222222222222',
  org_id: '11111111-1111-4111-8111-111111111111',
  name: 'Varsity',
  sport: 'wrestling',
};

function fakeFrom(response: { data: unknown; error: unknown }) {
  const order = jest.fn(async () => response);
  const is = jest.fn(() => ({ order }));
  const select = jest.fn(() => ({ is }));
  const from = jest.fn(() => ({ select }));
  const client = { from } as unknown as Parameters<typeof listMyTeams>[0];
  return { client, from, select, is, order };
}

describe('listMyTeams', () => {
  it('asks for live teams by name and maps the rows', async () => {
    const { client, from, select, is, order } = fakeFrom({ data: [TEAM], error: null });
    await expect(listMyTeams(client)).resolves.toEqual({
      ok: true,
      value: [{ id: TEAM.id, orgId: TEAM.org_id, name: 'Varsity', sport: 'wrestling' }],
    });
    expect(from).toHaveBeenCalledWith('teams');
    expect(select).toHaveBeenCalledWith('id, org_id, name, sport');
    expect(is).toHaveBeenCalledWith('deleted_at', null);
    expect(order).toHaveBeenCalledWith('name');
  });

  it('returns an empty list for someone with no teams', async () => {
    const { client } = fakeFrom({ data: [], error: null });
    await expect(listMyTeams(client)).resolves.toEqual({ ok: true, value: [] });
  });

  it('returns a plain message when the request fails', async () => {
    const { client } = fakeFrom({ data: null, error: { message: 'network' } });
    const result = await listMyTeams(client);
    expect(result).toEqual({ ok: false, message: 'We could not load your teams. Pull down to try again.' });
  });

  it('does not pass along rows that are not teams', async () => {
    const { client } = fakeFrom({ data: [{ id: 'nope' }], error: null });
    const result = await listMyTeams(client);
    expect(result.ok).toBe(false);
  });
});
