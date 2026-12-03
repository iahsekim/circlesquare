import { codeSchema, emailSchema, requestSignInCode, verifySignInCode } from '@/features/auth/email-code';

function fakeAuth(options: { otpError?: boolean; verifyError?: boolean } = {}) {
  const signInWithOtp = jest.fn(async () => ({ error: options.otpError ? new Error('boom') : null }));
  const verifyOtp = jest.fn(async () => ({ error: options.verifyError ? new Error('boom') : null }));
  // Only the two calls these functions use are faked.
  const client = { auth: { signInWithOtp, verifyOtp } } as unknown as Parameters<typeof requestSignInCode>[0];
  return { client, signInWithOtp, verifyOtp };
}

describe('emailSchema', () => {
  it('trims and lower-cases the address', () => {
    expect(emailSchema.parse('  Coach@Example.TEST ')).toBe('coach@example.test');
  });

  it.each(['', 'coach', 'coach@', '@example.test', 'coach example@test.test'])('rejects %p', (value) => {
    expect(emailSchema.safeParse(value).success).toBe(false);
  });

  it('rejects an address longer than 254 characters', () => {
    expect(emailSchema.safeParse(`${'a'.repeat(250)}@example.test`).success).toBe(false);
  });
});

describe('codeSchema', () => {
  it.each(['123456', ' 123456 ', '12345678'])('accepts %p', (value) => {
    expect(codeSchema.safeParse(value).success).toBe(true);
  });

  it.each(['', '12345', '12345a', '123 456', '12345678901'])('rejects %p', (value) => {
    expect(codeSchema.safeParse(value).success).toBe(false);
  });
});

describe('requestSignInCode', () => {
  it('signs in without creating an account when no birth date is given', async () => {
    const { client, signInWithOtp } = fakeAuth();
    await expect(requestSignInCode(client, ' Coach@Example.test ')).resolves.toEqual({
      ok: true,
      value: 'coach@example.test',
    });
    expect(signInWithOtp).toHaveBeenCalledWith({
      email: 'coach@example.test',
      options: { shouldCreateUser: false },
    });
  });

  it('creates an account and sends the birth date with it', async () => {
    const { client, signInWithOtp } = fakeAuth();
    await expect(requestSignInCode(client, 'new@example.test', '2010-04-09')).resolves.toEqual({
      ok: true,
      value: 'new@example.test',
    });
    expect(signInWithOtp).toHaveBeenCalledWith({
      email: 'new@example.test',
      options: { shouldCreateUser: true, data: { birth_date: '2010-04-09' } },
    });
  });

  it('does not call the server for a bad address', async () => {
    const { client, signInWithOtp } = fakeAuth();
    const result = await requestSignInCode(client, 'nope');
    expect(result).toEqual({ ok: false, message: 'Enter a valid email address.' });
    expect(signInWithOtp).not.toHaveBeenCalled();
  });

  it('points a sign-in failure at creating an account, without the server error', async () => {
    const { client } = fakeAuth({ otpError: true });
    const result = await requestSignInCode(client, 'coach@example.test');
    expect(result).toEqual({
      ok: false,
      message: 'We could not send the code. Check the address, or create an account if you are new.',
    });
  });

  it('returns a plain message when a new account cannot be sent a code', async () => {
    const { client } = fakeAuth({ otpError: true });
    const result = await requestSignInCode(client, 'new@example.test', '2010-04-09');
    expect(result).toEqual({ ok: false, message: 'We could not send the code. Check the address and try again.' });
  });
});

describe('verifySignInCode', () => {
  it('verifies an emailed code', async () => {
    const { client, verifyOtp } = fakeAuth();
    await expect(verifySignInCode(client, 'coach@example.test', ' 123456 ')).resolves.toEqual({ ok: true, value: true });
    expect(verifyOtp).toHaveBeenCalledWith({ email: 'coach@example.test', token: '123456', type: 'email' });
  });

  it('does not call the server for a bad code', async () => {
    const { client, verifyOtp } = fakeAuth();
    const result = await verifySignInCode(client, 'coach@example.test', 'abc');
    expect(result.ok).toBe(false);
    expect(verifyOtp).not.toHaveBeenCalled();
  });

  it('does not call the server for a bad address', async () => {
    const { client, verifyOtp } = fakeAuth();
    const result = await verifySignInCode(client, 'nope', '123456');
    expect(result).toEqual({ ok: false, message: 'Enter a valid email address.' });
    expect(verifyOtp).not.toHaveBeenCalled();
  });

  it('returns a plain message when the code is wrong or expired', async () => {
    const { client } = fakeAuth({ verifyError: true });
    const result = await verifySignInCode(client, 'coach@example.test', '123456');
    expect(result).toEqual({
      ok: false,
      message: 'That code did not work. It may have expired. Ask for a new one.',
    });
  });
});
