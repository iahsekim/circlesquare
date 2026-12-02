# Phase 0 gate review

Reviewed December 1, 2026. **Status: not passed yet.** The database is live on the development project and passes its checks there. The phone test, the first run of the GitHub checks, email sign-in and crash reporting are still open.

## What was checked and the result

| Check | Result |
| --- | --- |
| Type check (strict) | Pass |
| Lint | Pass |
| Secret check on every tracked file | Pass |
| Unit tests | 73 of 73 pass |
| Unit test coverage of logic | 100% of lines and branches |
| Database access tests | 97 of 97 pass, on Postgres 16 with a Supabase stand-in |
| Cross-team test (14 checks) | Pass: a coach in one org reads and changes nothing in another |
| Row-level security on every table | Pass (checked by a test, so a future table without it fails the build) |
| Tests catch a broken rule | Pass: three rules were broken on purpose and the tests failed each time |
| Dependency audit of what ships | No high or critical findings. 3 moderate, see Findings |
| iOS and Android bundles compile | Pass (`expo export` for both) |
| Migration applied to the `circlesquare-dev` Supabase project (Postgres 17) | Pass |
| Access checks on the real project, with Supabase's own roles and `auth.uid()` | 32 of 32 pass, including the cross-team checks. Run in a transaction that was rolled back, leaving no test data |
| Real project state | 7 of 7 tables have row-level security, 17 policies, no privileges for signed-out visitors |
| Supabase security advisor | No errors. 1 warning, see Finding 6 |

## Not checked yet, and why

| Item | Why | Who |
| --- | --- | --- |
| Email sign-in end to end | Needs the app running against the project, and a look at the project's email settings | Mike and Claude |
| App running on a real iPhone and Android phone | Needs Mike's Expo and Apple accounts | Mike |
| The CI workflow on GitHub | Needs the repo. The workflow file is written but has never run | Mike creates the repo, Claude pushes |
| gitleaks full-history scan | Runs in CI only | Same |
| Crash reporting | Needs a Sentry account and project key | Mike |
| Expo project health check | 18 of 20 checks pass. The other 2 need to reach Expo's servers, which this workspace cannot | Run `npx expo-doctor` on Mike's machine |

## Role matrix (Phase 0 tables)

R = read, W = change, C = create. "Own" means only their own row. Nobody can hard-delete anything.

| Table | Signed out | Outsider | Athlete or parent | Assistant coach | Head coach | Org admin |
| --- | --- | --- | --- | --- | --- | --- |
| profiles | none | R own, W own name | R own team's people, W own name | same | same | R everyone in the org, W own name |
| orgs | none | none | R | R | R | R, W |
| org_admins | none | none | none | none | none | R, C, remove (not the last one) |
| teams | none | none | R own team | R own team | R own team, rename | R all, C, rename, retire |
| seasons | none | none | R | R, C, W | R, C, W | R, C, W |
| team_memberships | none | none | R own team's roster | R | R, C, W on own team | R, C, W on all teams |
| audit_log | none | none | none | none | none | R own org |

Every cell with "none" or a limit has at least one test in `supabase/tests/001_core_identity_access.sql`.

## Personal data added in this phase

| Field | Why it is needed | Who sees it | When it is deleted |
| --- | --- | --- | --- |
| Email address (Supabase auth) | Sign-in | The person. Not exposed through the API | With the account, by the deletion job in Phase 6 |
| Full name (`profiles.full_name`) | So teammates and coaches know who is who | People on the same team, and the org's admins | Same |
| Team membership and role | Access control | People on the same team, and the org's admins | Kept as a soft-deleted row |
| Audit records (who changed what) | District requirement | Org admins of that org | After seven years |

No date of birth is collected yet. The age gate arrives in Phase 1.

## Abuse cases tested

1. **A coach from another school tries to read or take over a team.** Refused: 14 cross-team checks.
2. **An athlete or assistant coach tries to promote themselves or add a friend.** Refused: role changes and roster changes are limited to the head coach and org admins.
3. **A departing head coach tries to take the team with them** by retiring it, moving it to another org, or handing a membership to someone else. Refused: the team belongs to the org, and identity columns are frozen.
4. **Someone with database access tries to erase their tracks.** Refused: the audit log cannot be edited, deleted from, or emptied, even by the database owner.

## Findings

| # | Finding | Severity | Status |
| --- | --- | --- | --- |
| 1 | `minimatch` advisory (3 moderate) reached through `@expo/fingerprint`, a build tool inside Expo. It does not run in the app people download. The only automatic fix downgrades Expo by six versions. | Low | Accepted. Recheck at each Expo update |
| 2 | The full access tests run on plain Postgres with a stand-in for Supabase's roles and `auth.uid()`. | Medium | Closed. A 32-check subset passed on the real project on December 1, 2026 |
| 3 | Access tests are plain SQL run by `psql`, not pgTAP as the plan said. pgTAP could not be installed in this workspace. The tests work the same way in CI. | Low | Decide in Phase 1 whether to convert |
| 4 | Retired teams are still visible to their members through the API. The app hides them. | Low | Fix in Phase 1 with the roster work |
| 5 | An account cannot be deleted yet, because profile rows are never hard-deleted. | Low | Planned for Phase 6 (deletion jobs) |
| 6 | Supabase's advisor warns that `create_org_with_team` runs with elevated rights and can be called by any signed-in person. This is on purpose: it is the only way to found an org, it acts only for the caller, and it is covered by tests. Nothing limits how many orgs one person can create. | Low | Accepted. Add a per-person limit in Phase 1 |

No high-severity finding is open.

## Deviations from the build plan

- One Supabase project (development, `circlesquare-dev`, US East) exists now instead of three. Staging and production can wait until testers need them.
- The key name in the app is `EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, following Expo's current Supabase guide.
- The session is stored with `expo-sqlite`'s local storage, also following that guide.
