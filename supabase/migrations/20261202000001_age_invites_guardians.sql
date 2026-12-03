-- CircleSquare Phase 1, part 1: the age gate, team invites, parent links,
-- consent records, and three fixes found while testing Phase 0.
--
-- Person-level tables (profiles, guardianships, consents) belong to a person
-- and have no org_id: a parent link follows the athlete across every team.
-- Team-level tables (invites) trace to an org_id like everything else.

-- ---------------------------------------------------------------------------
-- 1. Age
--
-- Minimum age is 13. We keep a birth date only for people under 18, because
-- the rules change on their 18th birthday. For adults we keep only the fact
-- that they confirmed they are an adult.
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column birth_date           date,
  add column adult_confirmed_at   timestamptz,
  add column underage_blocked_at  timestamptz,
  add constraint profiles_age_one_kind
    check (birth_date is null or adult_confirmed_at is null);

create type public.age_status as enum ('unknown', 'under_13', 'minor', 'adult');

create function private.years_old(p_birth_date date)
returns integer
language sql
stable
set search_path = ''
as $$
  select extract(year from age((now() at time zone 'utc')::date, p_birth_date))::integer;
$$;

create function private.age_status(p_profile_id uuid)
returns public.age_status
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p.underage_blocked_at is not null then 'under_13'
    when p.adult_confirmed_at is not null then 'adult'
    when p.birth_date is null then 'unknown'
    when private.years_old(p.birth_date) < 13 then 'under_13'
    when private.years_old(p.birth_date) < 18 then 'minor'
    else 'adult'
  end::public.age_status
  from public.profiles p
  where p.id = p_profile_id;
$$;

-- Birth dates are private. Teammates and coaches read names, not ages.
revoke select on public.profiles from authenticated;
grant select (id, full_name, created_at, updated_at, deleted_at) on public.profiles to authenticated;

create function public.my_age_status()
returns public.age_status
language sql
stable
security definer
set search_path = ''
as $$
  select private.age_status((select auth.uid()));
$$;

-- Sets a person's age once. It cannot be changed afterwards from the app,
-- so nobody gets past the age gate by editing a birth date.
create function public.set_my_age(p_birth_date date)
returns public.age_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_years integer;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  if private.age_status(v_uid) <> 'unknown' then
    raise exception 'Your age is already set. Ask your school or club to correct it.' using errcode = 'P0001';
  end if;
  if p_birth_date is null or p_birth_date > (now() at time zone 'utc')::date or p_birth_date < date '1900-01-01' then
    raise exception 'Enter a real date of birth.' using errcode = 'P0001';
  end if;

  v_years := private.years_old(p_birth_date);

  if v_years < 13 then
    -- Keep no birth date. Flag the account so nothing else works and the
    -- deletion job removes it.
    update public.profiles set underage_blocked_at = now() where id = v_uid;
    return 'under_13';
  elsif v_years < 18 then
    update public.profiles set birth_date = p_birth_date where id = v_uid;
    return 'minor';
  else
    update public.profiles set adult_confirmed_at = now() where id = v_uid;
    return 'adult';
  end if;
end;
$$;

-- New accounts: the app asks for a birth date before it asks for an email
-- and sends it along with the sign-up. Under 13, the account is refused and
-- nothing is stored.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_raw text := new.raw_user_meta_data ->> 'birth_date';
  v_birth date;
  v_years integer;
begin
  if v_raw is not null and v_raw ~ '^\d{4}-\d{2}-\d{2}$' then
    begin
      v_birth := v_raw::date;
    exception when others then
      v_birth := null;
    end;
  end if;

  if v_birth is not null and v_birth <= (now() at time zone 'utc')::date and v_birth >= date '1900-01-01' then
    v_years := private.years_old(v_birth);
    if v_years < 13 then
      raise exception 'CircleSquare is for people 13 and older.' using errcode = 'P0001';
    elsif v_years < 18 then
      insert into public.profiles (id, birth_date) values (new.id, v_birth)
      on conflict (id) do nothing;
    else
      insert into public.profiles (id, adult_confirmed_at) values (new.id, now())
      on conflict (id) do nothing;
    end if;
  else
    insert into public.profiles (id) values (new.id)
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Team invites (one code per link or QR code)
-- ---------------------------------------------------------------------------

create table public.invites (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null,
  team_id     uuid not null,
  role        public.team_role not null check (role <> 'head_coach'),
  code        text not null unique
                default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
  max_uses    integer check (max_uses is null or max_uses > 0),
  use_count   integer not null default 0 check (use_count >= 0),
  expires_at  timestamptz not null default (now() + interval '30 days'),
  revoked_at  timestamptz,
  created_by  uuid not null references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  foreign key (team_id, org_id) references public.teams (id, org_id)
);

create index invites_team_idx on public.invites (team_id) where deleted_at is null;

create trigger invites_touch before update on public.invites
  for each row execute function private.touch_updated_at();
create trigger invites_no_delete before delete on public.invites
  for each row execute function private.block_hard_delete();
create trigger invites_identity before update on public.invites
  for each row execute function private.block_identity_change('id', 'org_id', 'team_id', 'role', 'code', 'created_by', 'created_at');
create trigger invites_audit after insert or update on public.invites
  for each row execute function private.write_audit();

alter table public.invites enable row level security;
revoke all on public.invites from anon, authenticated;
grant select, insert (org_id, team_id, role, max_uses, expires_at, created_by), update (revoked_at, deleted_at)
  on public.invites to authenticated;

-- Invite codes are secrets: only the people who can create them can read them.
create policy invites_select on public.invites
  for select to authenticated
  using (private.is_org_admin(org_id) or private.is_head_coach(team_id));

create policy invites_insert on public.invites
  for insert to authenticated
  with check (
    (private.is_org_admin(org_id) or private.is_head_coach(team_id))
    and created_by = (select auth.uid())
  );

create policy invites_update on public.invites
  for update to authenticated
  using (private.is_org_admin(org_id) or private.is_head_coach(team_id))
  with check (private.is_org_admin(org_id) or private.is_head_coach(team_id));

-- What a person sees before they join: which team, which role. Nothing else.
create function public.preview_invite(p_code text)
returns table (team_name text, org_name text, sport text, role public.team_role)
language sql
stable
security definer
set search_path = ''
as $$
  select t.name, o.name, t.sport, i.role
  from public.invites i
  join public.teams t on t.id = i.team_id
  join public.orgs o on o.id = i.org_id
  where (select auth.uid()) is not null
    and i.code = upper(btrim(p_code))
    and i.deleted_at is null and i.revoked_at is null
    and i.expires_at > now()
    and (i.max_uses is null or i.use_count < i.max_uses)
    and t.deleted_at is null and o.deleted_at is null;
$$;

create function public.accept_invite(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_invite public.invites%rowtype;
  v_age public.age_status;
  v_membership uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;

  select i.* into v_invite
  from public.invites i
  join public.teams t on t.id = i.team_id
  where i.code = upper(btrim(p_code))
    and i.deleted_at is null and i.revoked_at is null
    and i.expires_at > now()
    and (i.max_uses is null or i.use_count < i.max_uses)
    and t.deleted_at is null
  for update of i;

  if not found then
    raise exception 'That invite is not valid any more. Ask your coach for a new one.' using errcode = 'P0001';
  end if;

  v_age := private.age_status(v_uid);
  if v_age = 'unknown' then
    raise exception 'Tell us your date of birth before joining a team.' using errcode = 'P0001';
  elsif v_age = 'under_13' then
    raise exception 'CircleSquare is for people 13 and older.' using errcode = 'P0001';
  elsif v_age = 'minor' and v_invite.role <> 'athlete' then
    raise exception 'Only adults can join as a coach, parent or photographer.' using errcode = 'P0001';
  end if;

  select tm.id into v_membership
  from public.team_memberships tm
  where tm.team_id = v_invite.team_id and tm.profile_id = v_uid
    and tm.role = v_invite.role and tm.deleted_at is null;

  if v_membership is not null then
    update public.team_memberships set status = 'active'
    where id = v_membership and status <> 'active';
    return v_membership;
  end if;

  insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
  values (v_invite.org_id, v_invite.team_id, v_uid, v_invite.role, v_uid)
  returning id into v_membership;

  update public.invites set use_count = use_count + 1 where id = v_invite.id;

  return v_membership;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Parent links
-- ---------------------------------------------------------------------------

create type public.guardianship_status as enum ('pending', 'verified', 'revoked');

create table public.guardianships (
  id            uuid primary key default gen_random_uuid(),
  athlete_id    uuid not null references public.profiles (id),
  guardian_id   uuid references public.profiles (id),
  invite_email  text not null check (invite_email = lower(invite_email) and char_length(invite_email) between 3 and 254),
  code          text not null unique
                  default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
  status        public.guardianship_status not null default 'pending',
  expires_at    timestamptz not null default (now() + interval '14 days'),
  verified_at   timestamptz,
  revoked_at    timestamptz,
  created_by    uuid not null references public.profiles (id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  check (guardian_id is null or guardian_id <> athlete_id),
  check ((status = 'verified') = (verified_at is not null and guardian_id is not null) or status = 'revoked')
);

create unique index guardianships_one_live_pair
  on public.guardianships (athlete_id, guardian_id)
  where deleted_at is null and status = 'verified';
create index guardianships_athlete_idx on public.guardianships (athlete_id) where deleted_at is null;
create index guardianships_guardian_idx on public.guardianships (guardian_id) where deleted_at is null;

create trigger guardianships_touch before update on public.guardianships
  for each row execute function private.touch_updated_at();
create trigger guardianships_no_delete before delete on public.guardianships
  for each row execute function private.block_hard_delete();
create trigger guardianships_identity before update on public.guardianships
  for each row execute function private.block_identity_change('id', 'athlete_id', 'invite_email', 'code', 'created_by', 'created_at');

create function private.is_guardian_of(p_athlete_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.guardianships g
    where g.athlete_id = p_athlete_id
      and g.guardian_id = (select auth.uid())
      and g.status = 'verified'
      and g.deleted_at is null
  );
$$;

create function private.has_verified_guardian(p_athlete_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.guardianships g
    where g.athlete_id = p_athlete_id
      and g.status = 'verified'
      and g.deleted_at is null
  );
$$;

-- A coach of a team the athlete is on, or an admin of that team's org.
create function private.is_staff_of_athlete(p_athlete_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.team_memberships tm
    where tm.profile_id = p_athlete_id
      and tm.role = 'athlete'
      and tm.status = 'active'
      and tm.deleted_at is null
      and (private.is_team_staff(tm.team_id) or private.is_org_admin(tm.org_id))
  );
$$;

alter table public.guardianships enable row level security;
revoke all on public.guardianships from anon, authenticated;
-- The code and the invited email address are never readable through the API.
grant select (id, athlete_id, guardian_id, status, expires_at, verified_at, revoked_at, created_by, created_at, updated_at, deleted_at)
  on public.guardianships to authenticated;

create policy guardianships_select on public.guardianships
  for select to authenticated
  using (
    athlete_id = (select auth.uid())
    or guardian_id = (select auth.uid())
    or private.is_staff_of_athlete(athlete_id)
  );

-- An athlete, their coach, or their org admin names the parent's email.
-- The code is returned once, to whoever created the link.
create function public.invite_guardian(p_athlete_id uuid, p_email text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_email text := lower(btrim(p_email));
  v_code text;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  if not (p_athlete_id = v_uid or private.is_staff_of_athlete(p_athlete_id)) then
    raise exception 'You cannot add a parent for this athlete.' using errcode = '42501';
  end if;
  if private.age_status(p_athlete_id) not in ('minor', 'adult') then
    raise exception 'The athlete''s date of birth is needed first.' using errcode = 'P0001';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Enter a valid email address for the parent.' using errcode = 'P0001';
  end if;
  if exists (select 1 from auth.users u where u.id = p_athlete_id and lower(u.email) = v_email) then
    raise exception 'A parent needs their own email address, not the athlete''s.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.guardianships g
      where g.athlete_id = p_athlete_id and g.status = 'pending' and g.deleted_at is null
        and g.expires_at > now()) >= 5 then
    raise exception 'There are already several parent invites waiting. Cancel one first.' using errcode = 'P0001';
  end if;

  insert into public.guardianships (athlete_id, invite_email, created_by)
  values (p_athlete_id, v_email, v_uid)
  returning code into v_code;

  insert into public.audit_log (actor_id, action, target_table, target_id, detail)
  values (v_uid, 'guardian_invited', 'guardianships', p_athlete_id::text, '{}'::jsonb);

  return v_code;
end;
$$;

-- The parent accepts while signed in with the email address that was named.
-- That match is what "verified" means.
create function public.accept_guardian_invite(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_row public.guardianships%rowtype;
  v_email text;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  if private.age_status(v_uid) <> 'adult' then
    raise exception 'Only an adult can be linked as a parent or guardian.' using errcode = 'P0001';
  end if;

  select lower(u.email) into v_email from auth.users u where u.id = v_uid;

  select g.* into v_row
  from public.guardianships g
  where g.code = upper(btrim(p_code))
    and g.status = 'pending' and g.deleted_at is null and g.expires_at > now()
  for update;

  -- One message for every failure, so a guessed code reveals nothing.
  if not found or v_row.invite_email is distinct from v_email or v_row.athlete_id = v_uid then
    raise exception 'That code did not work. Sign in with the email address the invite was sent to, or ask for a new invite.'
      using errcode = 'P0001';
  end if;

  if exists (select 1 from public.guardianships g
             where g.athlete_id = v_row.athlete_id and g.guardian_id = v_uid
               and g.status = 'verified' and g.deleted_at is null) then
    update public.guardianships set status = 'revoked', revoked_at = now() where id = v_row.id;
    return v_row.id;
  end if;

  update public.guardianships
  set guardian_id = v_uid, status = 'verified', verified_at = now()
  where id = v_row.id;

  insert into public.audit_log (actor_id, action, target_table, target_id, detail)
  values (v_uid, 'guardian_verified', 'guardianships', v_row.id::text, '{}'::jsonb);

  return v_row.id;
end;
$$;

-- Who may end a parent link: the parent, the athlete's coach or org admin,
-- or the athlete once they are an adult. A minor cannot remove their parent.
create function public.revoke_guardianship(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_row public.guardianships%rowtype;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;

  select g.* into v_row from public.guardianships g
  where g.id = p_id and g.deleted_at is null and g.status <> 'revoked'
  for update;

  if not found or not (
    v_row.guardian_id = v_uid
    or private.is_staff_of_athlete(v_row.athlete_id)
    or (v_row.athlete_id = v_uid and private.age_status(v_uid) = 'adult')
    or (v_row.athlete_id = v_uid and v_row.status = 'pending' and v_row.created_by = v_uid)
  ) then
    raise exception 'You cannot remove this parent link.' using errcode = '42501';
  end if;

  update public.guardianships set status = 'revoked', revoked_at = now() where id = p_id;

  insert into public.audit_log (actor_id, action, target_table, target_id, detail)
  values (v_uid, 'guardian_revoked', 'guardianships', p_id::text, '{}'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Consent records (append-only)
-- ---------------------------------------------------------------------------

create table public.consents (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null references public.profiles (id),
  given_by    uuid not null references public.profiles (id),
  kind        text not null check (kind in ('terms', 'privacy', 'guardian_consent')),
  version     text not null check (char_length(version) between 1 and 40),
  created_at  timestamptz not null default now()
);

create index consents_profile_idx on public.consents (profile_id, kind, created_at desc);

create trigger consents_no_update before update on public.consents
  for each row execute function private.block_audit_change();
create trigger consents_no_delete before delete on public.consents
  for each row execute function private.block_audit_change();
create trigger consents_no_truncate before truncate on public.consents
  for each statement execute function private.block_audit_change();

alter table public.consents enable row level security;
revoke all on public.consents from anon, authenticated;
grant select on public.consents to authenticated;

create policy consents_select on public.consents
  for select to authenticated
  using (profile_id = (select auth.uid()) or given_by = (select auth.uid()));

-- A person consents for themselves. A verified parent consents for their child.
create function public.record_consent(p_kind text, p_version text, p_profile_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_about uuid := coalesce(p_profile_id, (select auth.uid()));
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  if p_kind = 'guardian_consent' then
    if v_about = v_uid or not private.is_guardian_of(v_about) then
      raise exception 'Only a verified parent or guardian can give this consent.' using errcode = '42501';
    end if;
  elsif v_about <> v_uid then
    raise exception 'You can only accept these terms for yourself.' using errcode = '42501';
  end if;

  insert into public.consents (profile_id, given_by, kind, version)
  values (v_about, v_uid, p_kind, btrim(p_version))
  returning id into v_id;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Fixes from Phase 0 testing
-- ---------------------------------------------------------------------------

-- 5a. A retired team disappears for its members. Org admins still see it.
drop policy teams_select on public.teams;
create policy teams_select on public.teams
  for select to authenticated
  using (
    private.is_org_admin(org_id)
    or (deleted_at is null and private.is_team_member(id))
  );

-- 5b. Founding an org: adults only, and no more than 3 a day or 10 in all.
create or replace function public.create_org_with_team(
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
  if private.age_status(v_uid) <> 'adult' then
    raise exception 'Only an adult can set up a school or club.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.orgs o where o.created_by = v_uid and o.created_at > now() - interval '1 day') >= 3
     or (select count(*) from public.orgs o where o.created_by = v_uid and o.deleted_at is null) >= 10 then
    raise exception 'You have set up several schools or clubs already. Add teams to one of those instead.' using errcode = 'P0001';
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

-- 5c. Adding another team to a school or club you already administer.
create function public.create_team_in_org(p_org_id uuid, p_team_name text, p_sport text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := (select auth.uid());
  v_team uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  if not private.is_org_admin(p_org_id) then
    raise exception 'Only an admin of this school or club can add a team.' using errcode = '42501';
  end if;

  insert into public.teams (org_id, name, sport, created_by)
  values (p_org_id, btrim(p_team_name), lower(btrim(p_sport)), v_uid)
  returning id into v_team;

  insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
  values (p_org_id, v_team, v_uid, 'head_coach', v_uid);

  return v_team;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Who may call what
-- ---------------------------------------------------------------------------

revoke all on function
  private.years_old(date),
  private.age_status(uuid),
  private.is_guardian_of(uuid),
  private.has_verified_guardian(uuid),
  private.is_staff_of_athlete(uuid)
from public;

grant execute on function
  private.years_old(date),
  private.age_status(uuid),
  private.is_guardian_of(uuid),
  private.has_verified_guardian(uuid),
  private.is_staff_of_athlete(uuid)
to authenticated, service_role;

revoke all on function
  public.my_age_status(),
  public.set_my_age(date),
  public.preview_invite(text),
  public.accept_invite(text),
  public.invite_guardian(uuid, text),
  public.accept_guardian_invite(text),
  public.revoke_guardianship(uuid),
  public.record_consent(text, text, uuid),
  public.create_team_in_org(uuid, text, text),
  public.create_org_with_team(text, public.org_kind, text, text)
from public, anon;

grant execute on function
  public.my_age_status(),
  public.set_my_age(date),
  public.preview_invite(text),
  public.accept_invite(text),
  public.invite_guardian(uuid, text),
  public.accept_guardian_invite(text),
  public.revoke_guardianship(uuid),
  public.record_consent(text, text, uuid),
  public.create_team_in_org(uuid, text, text),
  public.create_org_with_team(text, public.org_kind, text, text)
to authenticated;
