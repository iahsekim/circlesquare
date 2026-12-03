import {
  ageBand,
  fetchMyAgeStatus,
  parseBirthDate,
  setMyAge,
  toIsoDate,
  utcToday,
  yearsOld,
} from '@/features/age/age';

const today = { year: 2026, month: 12, day: 2 };

describe('utcToday', () => {
  it('reads the UTC calendar date, not the local one', () => {
    expect(utcToday(new Date('2026-12-02T23:30:00-07:00'))).toEqual({ year: 2026, month: 12, day: 3 });
    expect(utcToday(new Date('2026-01-05T00:00:00Z'))).toEqual({ year: 2026, month: 1, day: 5 });
  });

  it('defaults to now', () => {
    expect(utcToday().year).toBeGreaterThanOrEqual(2026);
  });
});

describe('yearsOld', () => {
  it.each([
    [{ year: 2013, month: 12, day: 2 }, 13, 'birthday is today'],
    [{ year: 2013, month: 12, day: 3 }, 12, 'birthday is tomorrow'],
    [{ year: 2013, month: 12, day: 1 }, 13, 'birthday was yesterday'],
    [{ year: 2013, month: 11, day: 30 }, 13, 'birthday was last month'],
    [{ year: 2014, month: 1, day: 1 }, 12, 'birthday is next month, next year'],
    [{ year: 2026, month: 12, day: 2 }, 0, 'born today'],
  ])('%j is %i (%s)', (birth, expected, _why) => {
    expect(yearsOld(birth, today)).toBe(expected);
  });

  it('counts a February 29 birthday from March 1 in a common year', () => {
    const leapBirth = { year: 2008, month: 2, day: 29 };
    expect(yearsOld(leapBirth, { year: 2026, month: 2, day: 28 })).toBe(17);
    expect(yearsOld(leapBirth, { year: 2026, month: 3, day: 1 })).toBe(18);
  });
});

describe('ageBand', () => {
  it.each([
    [{ year: 2013, month: 12, day: 3 }, 'under_13', 'one day short of 13'],
    [{ year: 2013, month: 12, day: 2 }, 'minor', 'the 13th birthday'],
    [{ year: 2008, month: 12, day: 3 }, 'minor', 'one day short of 18'],
    [{ year: 2008, month: 12, day: 2 }, 'adult', 'the 18th birthday'],
    [{ year: 1980, month: 6, day: 15 }, 'adult', 'well past 18'],
    [{ year: 2020, month: 1, day: 1 }, 'under_13', 'a young child'],
  ] as const)('%j is %s (%s)', (birth, expected, _why) => {
    expect(ageBand(birth, today)).toBe(expected);
  });
});

describe('toIsoDate', () => {
  it('pads the month and day', () => {
    expect(toIsoDate({ year: 2010, month: 4, day: 9 })).toBe('2010-04-09');
  });
});

describe('parseBirthDate', () => {
  it.each([
    ['04/09/2010', { year: 2010, month: 4, day: 9 }],
    ['4/9/2010', { year: 2010, month: 4, day: 9 }],
    [' 12-31-1999 ', { year: 1999, month: 12, day: 31 }],
    ['02.29.2008', { year: 2008, month: 2, day: 29 }],
    ['12/02/2026', { year: 2026, month: 12, day: 2 }],
  ])('reads %p', (input, expected) => {
    expect(parseBirthDate(input, today)).toEqual({ ok: true, value: expected });
  });

  it.each(['', 'April 9 2010', '2010-04-09', '04/09/10', '4/9', '04/09/20100'])('asks for the format when given %p', (input) => {
    const result = parseBirthDate(input, today);
    expect(result).toEqual({
      ok: false,
      message: 'Enter your date of birth as month, day and year. For example 04/09/2010.',
    });
  });

  it.each(['02/30/2010', '13/01/2010', '00/10/2010', '04/00/2010', '02/29/2009', '04/31/2010'])(
    'rejects %p because the date does not exist',
    (input) => {
      expect(parseBirthDate(input, today)).toEqual({
        ok: false,
        message: 'That date does not exist. Check the month and day.',
      });
    },
  );

  it('rejects a year before 1900', () => {
    expect(parseBirthDate('01/01/1899', today)).toEqual({
      ok: false,
      message: 'Check the year of your date of birth.',
    });
  });

  it('rejects tomorrow', () => {
    expect(parseBirthDate('12/03/2026', today)).toEqual({
      ok: false,
      message: 'A date of birth cannot be in the future.',
    });
  });
});

function fakeRpc(response: { data: unknown; error: unknown }) {
  const rpc = jest.fn(async () => response);
  return { client: { rpc } as unknown as Parameters<typeof fetchMyAgeStatus>[0], rpc };
}

describe('fetchMyAgeStatus', () => {
  it.each(['unknown', 'under_13', 'minor', 'adult'] as const)('returns %s', async (status) => {
    const { client, rpc } = fakeRpc({ data: status, error: null });
    await expect(fetchMyAgeStatus(client)).resolves.toEqual({ ok: true, value: status });
    expect(rpc).toHaveBeenCalledWith('my_age_status');
  });

  it('returns a plain message when the request fails', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'x' } });
    await expect(fetchMyAgeStatus(client)).resolves.toEqual({
      ok: false,
      message: 'We could not load your account. Try again in a moment.',
    });
  });

  it('does not accept an unexpected status', async () => {
    const { client } = fakeRpc({ data: 'senior', error: null });
    expect((await fetchMyAgeStatus(client)).ok).toBe(false);
  });
});

describe('setMyAge', () => {
  it('sends the date in the database format and returns the result', async () => {
    const { client, rpc } = fakeRpc({ data: 'minor', error: null });
    await expect(setMyAge(client, { year: 2010, month: 4, day: 9 })).resolves.toEqual({ ok: true, value: 'minor' });
    expect(rpc).toHaveBeenCalledWith('set_my_age', { p_birth_date: '2010-04-09' });
  });

  it('returns a plain message when the database refuses', async () => {
    const { client } = fakeRpc({ data: null, error: { message: 'already set' } });
    await expect(setMyAge(client, { year: 2010, month: 4, day: 9 })).resolves.toEqual({
      ok: false,
      message: 'We could not save your date of birth. Try again in a moment.',
    });
  });

  it('does not accept "unknown" as a saved age', async () => {
    const { client } = fakeRpc({ data: 'unknown', error: null });
    expect((await setMyAge(client, { year: 2010, month: 4, day: 9 })).ok).toBe(false);
  });
});
