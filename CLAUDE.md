# CircleSquare

A mobile-first team app for high school, college and club sports, by LuchaFit.
Three kinds of people use it: coaches, athletes (13 and older) and parents.

@AGENTS.md

## Rules that are never broken

1. **No one-on-one conversations.** No feature, screen, link or API call may let two people talk privately. Groups have three or more members.
2. **The team belongs to the org, not the coach.** Only an org admin creates, retires or moves a team.
3. **Every row traces to an `org_id`.** Every table has row-level security turned on in the same migration that creates it. The only exceptions are tables about a person rather than a team (`profiles`, `guardianships`, `consents`): they trace to a `profiles.id` instead, and are reached only by that person, their verified parent, or staff of a team the person is on.
4. **Roles live on `team_memberships`,** never on the account.
5. **No hard deletes.** Rows carry `deleted_at`. `DELETE` is revoked and blocked by a trigger.
6. **Sport-specific logic lives only in sport pack configuration,** never in app code or table design.
7. **The all-access database key is used only in edge functions,** never in the app. The app creates its Supabase client only in `src/lib/supabase.ts`.
8. **Claude API calls happen only on the server,** and every AI output shown to a person is labelled as AI.
9. **No real personal data** in tests, seed files, logs, error reports or prompts. Test people are made up and use `@example.test` addresses.
10. **Follow the precedent of established team apps** for how things are planned, organized and flow, unless reviews or the law say otherwise.

## How work is done

- One feature, one branch, one pull request. Never commit to `main`.
- Write the unit tests and the database access tests before or with the feature, in the same pull request.
- Every bug gets a test that fails before the fix and passes after it.
- Before saying a task is done, run `npm run check` and `npm run test:db`. Both must pass.
- A new table needs, in the same pull request: its policies, its grants, a role-by-role section in a `supabase/tests/NNN_*.sql` file, and a cross-team check.
- Error messages shown to people are plain sentences that say what to do next. Never show a raw server error.

## Commands

```bash
npm run check      # type check, lint, secret check, unit tests with coverage
npm run test:db    # apply every migration to a throwaway database and run the access tests
npm test           # unit tests only
npm start          # run the app
```

`npm run test:db` needs a Postgres 16 server reachable with `psql`.

## Layout

- `src/app/` screens only (Expo Router). No logic and no tests here.
- `src/features/<area>/` logic for one area, with its tests in `__tests__/`.
- `src/lib/` shared code: the Supabase client, config, result helpers.
- `supabase/migrations/` database changes, one timestamped file each, never edited after merge.
- `supabase/tests/` database access tests, plain SQL, run by `scripts/db-test.sh`.
- `docs/` gate reviews and decisions.

## Database conventions

- Timestamps are `timestamptz` in UTC. Ids are UUIDs.
- Helper functions used by policies live in the `private` schema, are `security definer`, and pin `search_path = ''`.
- Each migration ends by granting `authenticated` only the columns it may change. `anon` gets nothing.
- Identity columns (`id`, `org_id`, owner columns, `created_at`) are frozen by the `private.block_identity_change` trigger.
- Birth dates are kept only for people aged 13 to 17. Adults keep only `adult_confirmed_at`; under-13s keep only `underage_blocked_at`. The app can never select `birth_date`; it asks `my_age_status()`.
- Invite and parent codes are never selectable. They are returned once by the function that creates them.
- Sensitive changes are written to `audit_log` by the `private.write_audit` trigger. The audit log is append-only.

## Coverage rules

- Access rules, alert routing, encryption, weight management, and age and consent logic: every branch.
- Other logic: 80% of branches or more.
- Screens have no coverage target. They are covered by workflow tests.
