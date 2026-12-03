# Phase 1, part 1 review: age, invites, parents, consent

Date: 2026-12-02. Branch: `phase-1-roster`.

## What was built

- Age gate at 13. The date of birth is asked before the email. Under 13 is refused by the database before an account exists, and nothing is stored.
- Team invite codes (any role except head coach), with expiry, use limits and revoke.
- Parent links: an athlete or their staff names a parent's email; the link is verified when an adult signs in with that same email and enters the code.
- Consent records (terms, privacy, guardian consent), append-only.
- Fixes from user testing: adding a team to a school or club you already run; retired teams hidden from members; limits on founding orgs (3 a day, 10 in total).

## Checks run

| Check | Result |
| --- | --- |
| `npm run check` (types, lint, secret check, unit tests with coverage) | Pass, 154 tests |
| `npm run test:db` | Pass, 236 checks |
| Rules broken on purpose (8) | All 8 caught by the tests |
| iOS, Android and web bundles | All three compile |
| Hosted project after migration | 0 tables without row-level security, 0 grants to `anon`, birth date and codes not selectable |

## Decisions made (owner to confirm)

1. Adults' birth dates are not stored, only the fact and time they confirmed being an adult.
2. "Verified parent" means: signed in with the email address the athlete or coach named. No ID check.
3. A minor can join a team only as an athlete.
4. A person can found at most 3 schools or clubs a day and 10 in total.
5. Person-level tables (`profiles`, `guardianships`, `consents`) carry no `org_id`. CLAUDE.md rule 3 now says so.

## Open findings

- Low: seven trigger functions in the `private` schema still carry the default execute grant. They cannot be called outside a trigger and the schema is not exposed. Tidy in a later migration.
- Accepted: the advisor warns that signed-in users can run the `public` functions. That is the design; each one checks who is calling.
- Not yet built: emailing the parent code (it is returned to the caller for now), the parent-invite screens, roster, seasons, wrestling pack, lineups.
- No workflow (Maestro) tests yet; they wait on a phone or simulator.
