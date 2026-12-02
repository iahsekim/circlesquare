/**
 * The six roles a person can hold on a team. Roles live on a team
 * membership, never on the account: the same person can be a head coach
 * on one team and a parent on another.
 *
 * Keep this list in step with the team_role type in the database.
 */
export const TEAM_ROLES = [
  'head_coach',
  'assistant_coach',
  'team_parent',
  'photographer',
  'athlete',
  'parent',
] as const;

export type TeamRole = (typeof TEAM_ROLES)[number];

const STAFF_ROLES: readonly TeamRole[] = ['head_coach', 'assistant_coach'];

const ROLE_LABELS: Record<TeamRole, string> = {
  head_coach: 'Head coach',
  assistant_coach: 'Assistant coach',
  team_parent: 'Team parent',
  photographer: 'Photographer',
  athlete: 'Athlete',
  parent: 'Parent',
};

export function isTeamRole(value: unknown): value is TeamRole {
  return typeof value === 'string' && (TEAM_ROLES as readonly string[]).includes(value);
}

/** Coaches. The database applies the same rule in private.is_team_staff. */
export function isStaffRole(role: TeamRole): boolean {
  return STAFF_ROLES.includes(role);
}

/** Only a head coach (or an org admin) changes who is on a team. */
export function canManageRoster(role: TeamRole): boolean {
  return role === 'head_coach';
}

export function roleLabel(role: TeamRole): string {
  return ROLE_LABELS[role];
}
