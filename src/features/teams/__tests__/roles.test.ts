import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { canManageRoster, isStaffRole, isTeamRole, roleLabel, TEAM_ROLES } from '@/features/teams/roles';

describe('team roles', () => {
  it('has the six roles', () => {
    expect(TEAM_ROLES).toHaveLength(6);
  });

  it.each([
    ['head_coach', true],
    ['assistant_coach', true],
    ['team_parent', false],
    ['photographer', false],
    ['athlete', false],
    ['parent', false],
  ] as const)('%s is staff: %p', (role, expected) => {
    expect(isStaffRole(role)).toBe(expected);
  });

  it.each([
    ['head_coach', true],
    ['assistant_coach', false],
    ['team_parent', false],
    ['photographer', false],
    ['athlete', false],
    ['parent', false],
  ] as const)('%s can manage the roster: %p', (role, expected) => {
    expect(canManageRoster(role)).toBe(expected);
  });

  it('recognises a role and rejects anything else', () => {
    expect(isTeamRole('athlete')).toBe(true);
    expect(isTeamRole('org_admin')).toBe(false);
    expect(isTeamRole('')).toBe(false);
    expect(isTeamRole(null)).toBe(false);
    expect(isTeamRole(7)).toBe(false);
  });

  it('has a readable label for every role', () => {
    for (const role of TEAM_ROLES) {
      expect(roleLabel(role)).toMatch(/^[A-Z][a-z]+( [a-z]+)?$/);
    }
  });
});

describe('agreement with the database', () => {
  const migration = readFileSync(
    join(__dirname, '../../../../supabase/migrations/20261201000001_core_identity.sql'),
    'utf8',
  );

  it('lists exactly the roles the database accepts', () => {
    const match = /create type public\.team_role as enum \(([^)]*)\)/.exec(migration);
    const inDatabase = (match?.[1] ?? '').split(',').map((value) => value.trim().replace(/'/g, ''));
    expect([...TEAM_ROLES].sort()).toEqual(inDatabase.sort());
  });

  it('treats the same roles as staff that the database does', () => {
    const match = /create function private\.is_team_staff[\s\S]*?tm\.role in \(([^)]*)\)/.exec(migration);
    const inDatabase = (match?.[1] ?? '').split(',').map((value) => value.trim().replace(/'/g, ''));
    expect(TEAM_ROLES.filter(isStaffRole).sort()).toEqual(inDatabase.sort());
  });
});
