# CircleSquare

A mobile-first team app for high school, college and club sports, by LuchaFit.

The build plan, data model and district checklist live in Claude docs. The rules for working in this repo are in [CLAUDE.md](CLAUDE.md).

## First-time setup

1. Install Node 22 and run `npm install`.
2. Copy `.env.example` to `.env.local` and fill in the Supabase URL and publishable key for the development project.
3. Run `npm start` and open the app in a development build or simulator.

## Checks

| Command | What it does |
| --- | --- |
| `npm run check` | Type check, lint, secret check, and unit tests with coverage |
| `npm run test:db` | Applies every migration to a throwaway Postgres database and runs the access tests |
| `npm audit --omit=dev --audit-level=high` | Fails on a high or critical finding in anything that ships |

The same checks run on every pull request (`.github/workflows/checks.yml`).

`npm run test:db` needs a Postgres 16 server you can reach with `psql`. It never touches a Supabase project.

## Database

Migrations are in `supabase/migrations/`. Apply them to the development project with the Supabase CLI (`supabase db push`) or through Claude. Never edit a migration after it has merged. Add a new one.
