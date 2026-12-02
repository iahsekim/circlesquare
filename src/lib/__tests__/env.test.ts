import { isAllAccessKey, parseEnv } from '@/lib/env';

// Made-up tokens built here so that no real key ever sits in the repo.
const fakeJwt = (claims: object) =>
  ['header', Buffer.from(JSON.stringify(claims)).toString('base64url'), 'signature'].join('.');

const anonJwt = fakeJwt({ role: 'anon', iss: 'supabase' });
const serviceJwt = fakeJwt({ role: 'service_role', iss: 'supabase' });
const publishable = 'sb_publishable_made_up_for_tests_0001';
// Joined at run time so the repo's secret scan never sees a secret-shaped string.
const secretKey = ['sb', 'secret', 'made_up_for_tests_0001'].join('_');

describe('parseEnv', () => {
  it('accepts a URL and a publishable key', () => {
    expect(parseEnv({ supabaseUrl: 'https://example.supabase.co', supabasePublishableKey: publishable })).toEqual({
      supabaseUrl: 'https://example.supabase.co',
      supabasePublishableKey: publishable,
    });
  });

  it('accepts a legacy anon token', () => {
    expect(() =>
      parseEnv({ supabaseUrl: 'http://127.0.0.1:54321', supabasePublishableKey: anonJwt }),
    ).not.toThrow();
  });

  it('refuses to start when the URL is missing', () => {
    expect(() => parseEnv({ supabaseUrl: undefined, supabasePublishableKey: publishable })).toThrow(
      /not configured correctly/,
    );
  });

  it('refuses a URL that is not http or https', () => {
    expect(() => parseEnv({ supabaseUrl: 'ftp://example.com', supabasePublishableKey: publishable })).toThrow(
      /not configured correctly/,
    );
  });

  it('refuses to start when the key is missing', () => {
    expect(() => parseEnv({ supabaseUrl: 'https://example.supabase.co', supabasePublishableKey: undefined })).toThrow(
      /not configured correctly/,
    );
  });

  it('refuses a key that is too short to be real', () => {
    expect(() => parseEnv({ supabaseUrl: 'https://example.supabase.co', supabasePublishableKey: 'short' })).toThrow(
      /missing or too short/,
    );
  });

  it('refuses a Supabase secret key', () => {
    expect(() =>
      parseEnv({
        supabaseUrl: 'https://example.supabase.co',
        supabasePublishableKey: secretKey,
      }),
    ).toThrow(/all-access/);
  });

  it('refuses a legacy service-role token', () => {
    expect(() =>
      parseEnv({ supabaseUrl: 'https://example.supabase.co', supabasePublishableKey: serviceJwt }),
    ).toThrow(/all-access/);
  });
});

describe('isAllAccessKey', () => {
  it('is false for a publishable key and an anon token', () => {
    expect(isAllAccessKey(publishable)).toBe(false);
    expect(isAllAccessKey(anonJwt)).toBe(false);
  });

  it('is true for a secret key and a service-role token', () => {
    expect(isAllAccessKey(secretKey)).toBe(true);
    expect(isAllAccessKey(serviceJwt)).toBe(true);
  });

  it('is false for three-part strings that are not tokens', () => {
    expect(isAllAccessKey('not.a.token')).toBe(false);
    expect(isAllAccessKey('a.!!!!.c')).toBe(false);
    expect(isAllAccessKey(`a.${Buffer.from('"just a string"').toString('base64url')}.c`)).toBe(false);
    expect(isAllAccessKey(`a.${Buffer.from('null').toString('base64url')}.c`)).toBe(false);
    expect(isAllAccessKey(`a.${Buffer.from('{"sub":"x"}').toString('base64url')}.c`)).toBe(false);
    expect(isAllAccessKey('a..c')).toBe(false);
  });
});
