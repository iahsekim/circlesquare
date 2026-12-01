-- CircleSquare Phase 0: identity, orgs, teams, memberships, audit log.
--
-- Rules this file follows (see CLAUDE.md):
--   * every row traces to an org_id
--   * roles live on team_memberships, never on the account
--   * no hard deletes: rows carry deleted_at, and DELETE is blocked
--   * row-level security is on for every table
--   * timestamps are UTC (timestamptz), ids are UUIDs
--   * the audit log is append-only

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

create type public.org_kind as enum ('school', 'college', 'club', 'independent');

create type public.team_role as enum (
  'head_coach',
  'assistant_coach',
  'team_parent',
  'photographer',
  'athlete',
  'parent'
);

create type public.membership_status as enum ('active', 'invited', 'removed');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.profiles (
  id          uuid primary key references auth.users (id),
  full_name   text not null default '' check (char_length(full_name) <= 120),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create table public.orgs (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 120),
  kind        public.org_kind not null,
  created_by  uuid not null references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create table public.org_admins (
  org_id      uuid not null references public.orgs (id),
  profile_id  uuid not null references public.profiles (id),
  created_by  uuid references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  primary key (org_id, profile_id)
);

create table public.teams (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs (id),
  name        text not null check (char_length(name) between 1 and 120),
  sport       text not null check (char_length(sport) between 1 and 60),
  created_by  uuid not null references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  unique (id, org_id)
);

create table public.seasons (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null,
  team_id     uuid not null,
  name        text not null check (char_length(name) between 1 and 120),
  starts_on   date not null,
  ends_on     date not null,
  created_by  uuid not null references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  check (ends_on >= starts_on),
  foreign key (team_id, org_id) references public.teams (id, org_id)
);

create table public.team_memberships (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null,
  team_id     uuid not null,
  profile_id  uuid not null references public.profiles (id),
  role        public.team_role not null,
  status      public.membership_status not null default 'active',
  created_by  uuid references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  foreign key (team_id, org_id) references public.teams (id, org_id)
);

-- A person holds a given role on a team at most once while the row is live.
create unique index team_memberships_one_live_role
  on public.team_memberships (team_id, profile_id, role)
  where deleted_at is null;

create index team_memberships_profile_idx on public.team_memberships (profile_id) where deleted_at is null;
create index team_memberships_team_idx on public.team_memberships (team_id) where deleted_at is null;
create index teams_org_idx on public.teams (org_id) where deleted_at is null;
create index seasons_team_idx on public.seasons (team_id) where deleted_at is null;
create index org_admins_profile_idx on public.org_admins (profile_id) where deleted_at is null;

create table public.audit_log (
  id            bigint generated always as identity primary key,
  org_id        uuid references public.orgs (id),
  actor_id      uuid,
  action        text not null,
  target_table  text not null,
  target_id     text not null,
  detail        jsonb not null default '{}'::jsonb,
  created_at    timestamptz not null default now()
);

create index audit_log_org_idx on public.audit_log (org_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Access helper functions
--
-- They live in the private schema so they are not callable through the API,
-- and they run as the owner so policies can read membership rows without
-- recursing into the policies on those same tables.
-- ---------------------------------------------------------------------------

create function private.is_org_admin(p_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.org_admins oa
    where oa.org_id = p_org_id
      and oa.profile_id = (select auth.uid())
      and oa.deleted_at is null
  );
$$;

create function private.is_team_member(p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.team_memberships tm
    where tm.team_id = p_team_id
      and tm.profile_id = (select auth.uid())
      and tm.status = 'active'
      and tm.deleted_at is null
  );
$$;

create function private.is_team_staff(p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.team_memberships tm
    where tm.team_id = p_team_id
      and tm.profile_id = (select auth.uid())
      and tm.role in ('head_coach', 'assistant_coach')
      and tm.status = 'active'
      and tm.deleted_at is null
  );
$$;

create function private.is_head_coach(p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.team_memberships tm
    where tm.team_id = p_team_id
      and tm.profile_id = (select auth.uid())
      and tm.role = 'head_coach'
      and tm.status = 'active'
      and tm.deleted_at is null
  );
$$;

create function private.is_org_member(p_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.team_memberships tm
    where tm.org_id = p_org_id
      and tm.profile_id = (select auth.uid())
      and tm.status = 'active'
      and tm.deleted_at is null
  );
$$;

-- True when the signed-in person may see another person's profile:
-- they share a live team, or the signed-in person administers an org
-- that the other person belongs to or administers.
create function private.can_see_profile(p_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    p_profile_id = (select auth.uid())
    or exists (
      select 1
      from public.team_memberships mine
      join public.team_memberships theirs on theirs.team_id = mine.team_id
      where mine.profile_id = (select auth.uid())
        and mine.status = 'active' and mine.deleted_at is null
        and theirs.profile_id = p_profile_id
        and theirs.status = 'active' and theirs.deleted_at is null
    )
    or exists (
      select 1
      from public.org_admins oa
      where oa.profile_id = (select auth.uid())
        and oa.deleted_at is null
        and (
          exists (
            select 1 from public.team_memberships tm
            where tm.org_id = oa.org_id
              and tm.profile_id = p_profile_id
              and tm.deleted_at is null
          )
          or exists (
            select 1 from public.org_admins other
            where other.org_id = oa.org_id
              and other.profile_id = p_profile_id
              and other.deleted_at is null
          )
        )
    );
$$;

revoke all on function
  private.is_org_admin(uuid),
  private.is_team_member(uuid),
  private.is_team_staff(uuid),
  private.is_head_coach(uuid),
  private.is_org_member(uuid),
  private.can_see_profile(uuid)
from public;

grant execute on function
  private.is_org_admin(uuid),
  private.is_team_member(uuid),
  private.is_team_staff(uuid),
  private.is_head_coach(uuid),
  private.is_org_member(uuid),
  private.can_see_profile(uuid)
to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Triggers: timestamps, no hard deletes, append-only audit log, audit writes
-- ---------------------------------------------------------------------------

create function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create function private.block_hard_delete()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Rows in % are never deleted. Set deleted_at instead.', tg_table_name
    using errcode = 'P0001';
end;
$$;

create function private.block_audit_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'The audit log is append-only.' using errcode = 'P0001';
end;
$$;

-- Columns that identify a row or its owner can never be changed after insert.
create function private.block_identity_change()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  old_row jsonb := to_jsonb(old);
  new_row jsonb := to_jsonb(new);
  col text;
begin
  foreach col in array tg_argv loop
    if (old_row -> col) is distinct from (new_row -> col) then
      raise exception 'Column % on % cannot be changed.', col, tg_table_name
        using errcode = 'P0001';
    end if;
  end loop;
  return new;
end;
$$;

create function private.write_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  row_data jsonb := to_jsonb(new);
  v_org_id uuid;
  v_target text;
begin
  if tg_table_name = 'orgs' then
    v_org_id := new.id;
    v_target := new.id::text;
  elsif tg_table_name = 'org_admins' then
    v_org_id := new.org_id;
    v_target := new.org_id::text || ':' || new.profile_id::text;
  else
    v_org_id := (row_data ->> 'org_id')::uuid;
    v_target := row_data ->> 'id';
  end if;

  insert into public.audit_log (org_id, actor_id, action, target_table, target_id, detail)
  values (
    v_org_id,
    (select auth.uid()),
    lower(tg_op),
    tg_table_name,
    v_target,
    case
      when tg_op = 'UPDATE' then jsonb_build_object('before', to_jsonb(old), 'after', row_data)
      else jsonb_build_object('after', row_data)
    end
  );
  return new;
end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function private.touch_updated_at();
create trigger orgs_touch before update on public.orgs
  for each row execute function private.touch_updated_at();
create trigger org_admins_touch before update on public.org_admins
  for each row execute function private.touch_updated_at();
create trigger teams_touch before update on public.teams
  for each row execute function private.touch_updated_at();
create trigger seasons_touch before update on public.seasons
  for each row execute function private.touch_updated_at();
create trigger team_memberships_touch before update on public.team_memberships
  for each row execute function private.touch_updated_at();

create trigger profiles_no_delete before delete on public.profiles
  for each row execute function private.block_hard_delete();
create trigger orgs_no_delete before delete on public.orgs
  for each row execute function private.block_hard_delete();
create trigger org_admins_no_delete before delete on public.org_admins
  for each row execute function private.block_hard_delete();
create trigger teams_no_delete before delete on public.teams
  for each row execute function private.block_hard_delete();
create trigger seasons_no_delete before delete on public.seasons
  for each row execute function private.block_hard_delete();
create trigger team_memberships_no_delete before delete on public.team_memberships
  for each row execute function private.block_hard_delete();

create trigger audit_log_no_update before update on public.audit_log
  for each row execute function private.block_audit_change();
create trigger audit_log_no_delete before delete on public.audit_log
  for each row execute function private.block_audit_change();
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function private.block_audit_change();

create trigger orgs_identity before update on public.orgs
  for each row execute function private.block_identity_change('id', 'created_by', 'created_at');
create trigger org_admins_identity before update on public.org_admins
  for each row execute function private.block_identity_change('org_id', 'profile_id', 'created_at');
create trigger teams_identity before update on public.teams
  for each row execute function private.block_identity_change('id', 'org_id', 'created_by', 'created_at');
create trigger seasons_identity before update on public.seasons
  for each row execute function private.block_identity_change('id', 'org_id', 'team_id', 'created_by', 'created_at');
create trigger team_memberships_identity before update on public.team_memberships
  for each row execute function private.block_identity_change('id', 'org_id', 'team_id', 'profile_id', 'created_at');
create trigger profiles_identity before update on public.profiles
  for each row execute function private.block_identity_change('id', 'created_at');

create trigger orgs_audit after insert or update on public.orgs
  for each row execute function private.write_audit();
create trigger org_admins_audit after insert or update on public.org_admins
  for each row execute function private.write_audit();
create trigger teams_audit after insert or update on public.teams
  for each row execute function private.write_audit();
create trigger seasons_audit after insert or update on public.seasons
  for each row execute function private.write_audit();
create trigger team_memberships_audit after insert or update on public.team_memberships
  for each row execute function private.write_audit();

-- A profile row is made for every new account.
create function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id)
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.handle_new_user();

-- An org always keeps at least one live admin, so it can never be orphaned.
create function private.keep_one_org_admin()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.deleted_at is null and new.deleted_at is not null then
    if not exists (
      select 1 from public.org_admins oa
      where oa.org_id = new.org_id
        and oa.profile_id <> new.profile_id
        and oa.deleted_at is null
    ) then
      raise exception 'An org must keep at least one admin.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

create trigger org_admins_keep_one before update on public.org_admins
  for each row execute function private.keep_one_org_admin();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.profiles          enable row level security;
alter table public.orgs              enable row level security;
alter table public.org_admins        enable row level security;
alter table public.teams             enable row level security;
alter table public.seasons           enable row level security;
alter table public.team_memberships  enable row level security;
alter table public.audit_log         enable row level security;

-- Signed-out visitors get nothing. Signed-in people get only what the
-- policies below allow. Nobody gets DELETE.
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

-- Supabase grants new tables to these roles by default. Turn that off so a
-- future table is closed until its migration opens it on purpose.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from anon, authenticated, public;

grant select, update (full_name)                      on public.profiles         to authenticated;
grant select, update (name, kind, deleted_at)         on public.orgs             to authenticated;
grant select, insert, update (deleted_at)             on public.org_admins       to authenticated;
grant select, insert, update (name, sport, deleted_at) on public.teams           to authenticated;
grant select, insert, update (name, starts_on, ends_on, deleted_at) on public.seasons to authenticated;
grant select, insert, update (role, status, deleted_at) on public.team_memberships to authenticated;
grant select                                          on public.audit_log        to authenticated;

-- profiles
create policy profiles_select on public.profiles
  for select to authenticated
  using (private.can_see_profile(id));

create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- orgs: created only through create_org_with_team()
create policy orgs_select on public.orgs
  for select to authenticated
  using (private.is_org_admin(id) or private.is_org_member(id));

create policy orgs_update on public.orgs
  for update to authenticated
  using (private.is_org_admin(id))
  with check (private.is_org_admin(id));

-- org_admins
create policy org_admins_select on public.org_admins
  for select to authenticated
  using (profile_id = (select auth.uid()) or private.is_org_admin(org_id));

create policy org_admins_insert on public.org_admins
  for insert to authenticated
  with check (private.is_org_admin(org_id) and created_by = (select auth.uid()));

create policy org_admins_update on public.org_admins
  for update to authenticated
  using (private.is_org_admin(org_id))
  with check (private.is_org_admin(org_id));

-- teams: a team belongs to its org, so only org admins create one
create policy teams_select on public.teams
  for select to authenticated
  using (private.is_org_admin(org_id) or private.is_team_member(id));

create policy teams_insert on public.teams
  for insert to authenticated
  with check (private.is_org_admin(org_id) and created_by = (select auth.uid()));

create policy teams_update on public.teams
  for update to authenticated
  using (private.is_org_admin(org_id) or private.is_head_coach(id))
  -- a head coach may rename the team; only the org may retire it
  with check (
    private.is_org_admin(org_id)
    or (private.is_head_coach(id) and deleted_at is null)
  );

-- seasons
create policy seasons_select on public.seasons
  for select to authenticated
  using (private.is_org_admin(org_id) or private.is_team_member(team_id));

create policy seasons_insert on public.seasons
  for insert to authenticated
  with check (
    (private.is_org_admin(org_id) or private.is_team_staff(team_id))
    and created_by = (select auth.uid())
  );

create policy seasons_update on public.seasons
  for update to authenticated
  using (private.is_org_admin(org_id) or private.is_team_staff(team_id))
  with check (private.is_org_admin(org_id) or private.is_team_staff(team_id));

-- team_memberships: members see their team's roster; only an org admin or
-- the team's head coach changes it. Invites arrive in Phase 1.
create policy team_memberships_select on public.team_memberships
  for select to authenticated
  using (
    profile_id = (select auth.uid())
    or private.is_org_admin(org_id)
    or private.is_team_member(team_id)
  );

create policy team_memberships_insert on public.team_memberships
  for insert to authenticated
  with check (
    (private.is_org_admin(org_id) or private.is_head_coach(team_id))
    and created_by = (select auth.uid())
  );

create policy team_memberships_update on public.team_memberships
  for update to authenticated
  using (private.is_org_admin(org_id) or private.is_head_coach(team_id))
  with check (private.is_org_admin(org_id) or private.is_head_coach(team_id));

-- audit_log: org admins read their org's records. Nobody writes it directly.
create policy audit_log_select on public.audit_log
  for select to authenticated
  using (org_id is not null and private.is_org_admin(org_id));

-- ---------------------------------------------------------------------------
-- The one way to start: a signed-in person creates an org and its first team,
-- and becomes that org's admin and that team's head coach.
-- ---------------------------------------------------------------------------

create function public.create_org_with_team(
  p_org_name  text,
  p_org_kind  public.org_kind,
  p_team_name text,
  p_sport     text
)
returns table (new_org_id uuid, new_team_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := (select auth.uid());
  v_org  uuid;
  v_team uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;

  insert into public.orgs (name, kind, created_by)
  values (btrim(p_org_name), p_org_kind, v_uid)
  returning id into v_org;

  insert into public.org_admins (org_id, profile_id, created_by)
  values (v_org, v_uid, v_uid);

  insert into public.teams (org_id, name, sport, created_by)
  values (v_org, btrim(p_team_name), lower(btrim(p_sport)), v_uid)
  returning id into v_team;

  insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
  values (v_org, v_team, v_uid, 'head_coach', v_uid);

  return query select v_org, v_team;
end;
$$;

revoke all on function public.create_org_with_team(text, public.org_kind, text, text) from public, anon;
grant execute on function public.create_org_with_team(text, public.org_kind, text, text) to authenticated;
