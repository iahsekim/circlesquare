import { fail, firstIssue, ok } from '@/lib/result';

describe('result helpers', () => {
  it('wraps a value', () => {
    expect(ok(3)).toEqual({ ok: true, value: 3 });
  });

  it('wraps a message', () => {
    expect(fail('Nope.')).toEqual({ ok: false, message: 'Nope.' });
  });

  it('returns the first problem from a failed form check', () => {
    expect(firstIssue({ issues: [{ message: 'First.' }, { message: 'Second.' }] })).toBe('First.');
  });

  it('falls back to a general message when no problem is listed', () => {
    expect(firstIssue({ issues: [] })).toBe('Check what you entered and try again.');
  });
});
