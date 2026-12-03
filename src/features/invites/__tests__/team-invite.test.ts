import { acceptInvite, normalizeInviteCode, previewInvite } from '@/features/invites/team-invite';

const CODE = '0A1B2C3D4E5F';
const MEMBERSHIP = '33333333-3333-4333-8333-333333333333';

function fakeRpc(response: { data: unknown; error: unknown }) {
  const rpc = jest.fn(async () => response);
  return { client: { rpc } as unknown as Parameters<typeof previewInvite>[0], rpc };
}

describe('normalizeInviteCode', () => {
  it.each([CODE, '0a1b2c3d4e5f', ' 0A1B 2C3D 4E5F ', '0a1b-2c3d-4e5f'])('accepts %p', (input) => {
    expect(normalizeInviteCode(input)).toEqual({ ok: true, value: CODE });
  });

  it.each(['', '0A1B2C3D4E5', '0A1B2C3D4E5F0', '0A1B2C3D4E5G', 'ZZZZZZZZZZZZ'])('rejects %p', (input) => {
    expect(normalizeInviteCode(input).ok).toBe(false);
  });
});

describe('previewInvite', () => {
  it('shows the team and role', async () => {
    const { client, rpc } = fakeRpc({
      data: [{ team_name: 'Varsity', org_name: 'Central High', sport: 'wrestling', role: 'athlete' }],
      error: null,
    });
    await expect(previewInvite(client, ' 0a1b 2c3d 4e5f ')).resolves.toEqual({
      ok: true,
      value: { teamName: 'Varsity', orgName: 'Central High', sport: 'wrestling', role: 'athlete' },
    });
    expect(rpc).toHaveBeenCalledWith('preview_invite', { p_code: CODE });
  });

  it('does not call the database for a malformed code', async () => {
    const { client, rpc } = fakeRpc({ data: [], error: null });
    expect((await previewInvite(client, 'nope')).ok).toBe(false);
    expect(rpc).not.toHaveBeenCalled();
  });

  it.each([[[]], [null], [[{ team_name: 'V', org_name: 'C', sport: 'w', role: 'owner' }]]])(
    'says the invite is not valid for the reply %j',
    async (data) => {
      const { client } = fakeRpc({ data, error: null });
      await expect(previewInvite(client, CODE)).resolves.toEqual({
        ok: false,
        message: 'That invite is not valid any more. Ask your coach for a new one.',
      });
    },
  );

  it('returns a plain message when the request fails', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'network' } });
    await expect(previewInvite(client, CODE)).resolves.toEqual({
      ok: false,
      message: 'We could not check that code. Try again in a moment.',
    });
  });
});

describe('acceptInvite', () => {
  it('joins and returns the membership id', async () => {
    const { client, rpc } = fakeRpc({ data: MEMBERSHIP, error: null });
    await expect(acceptInvite(client, CODE)).resolves.toEqual({ ok: true, value: MEMBERSHIP });
    expect(rpc).toHaveBeenCalledWith('accept_invite', { p_code: CODE });
  });

  it('does not call the database for a malformed code', async () => {
    const { client, rpc } = fakeRpc({ data: null, error: null });
    expect((await acceptInvite(client, '')).ok).toBe(false);
    expect(rpc).not.toHaveBeenCalled();
  });

  it.each([
    'That invite is not valid any more. Ask your coach for a new one.',
    'Tell us your date of birth before joining a team.',
    'CircleSquare is for people 13 and older.',
    'Only adults can join as a coach, parent or photographer.',
  ])('passes on the refusal %p', async (sentence) => {
    const { client } = fakeRpc({ data: null, error: { message: sentence } });
    await expect(acceptInvite(client, CODE)).resolves.toEqual({ ok: false, message: sentence });
  });

  it('never shows an unexpected server error', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'relation "x" does not exist' } });
    await expect(acceptInvite(client, CODE)).resolves.toEqual({
      ok: false,
      message: 'We could not add you to the team. Try again in a moment.',
    });
  });

  it('does not report success for an unexpected reply', async () => {
    const { client } = fakeRpc({ data: 'not-a-uuid', error: null });
    expect((await acceptInvite(client, CODE)).ok).toBe(false);
  });
});
