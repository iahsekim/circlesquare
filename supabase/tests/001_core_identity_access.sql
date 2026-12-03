-- Access tests for the Phase 0 tables.
-- Run with scripts/db-test.sh. Everything happens in one transaction that
-- is rolled back, and every person here is made up.

begin;

-- People
--   a = coach who founds Org One (org admin + head coach of Team One)
--   b = coach who founds Org Two (org admin + head coach of Team Two)
--   c = athlete on Team One          d = parent on Team One
--   e = assistant coach on Team One  f = outsider with no team
--   h = head coach of Team Three (Org One), not an org admin
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test', null),
  ('00000000-0000-0000-0000-00000000000d', 'd@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000e', 'e@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000f', 'f@example.test', null),
  ('00000000-0000-0000-0000-000000000011', 'h@example.test', '{"birth_date":"1985-01-01"}');

create table tests.ids (key text primary key, id uuid not null);
grant select on tests.ids to anon, authenticated;

select tests.ok(
  (select count(*) from public.profiles) = 7,
  'a profile row is created for every new account');

-- ---------------------------------------------------------------------------
-- 1. Structure: nothing is open by default
-- ---------------------------------------------------------------------------

select tests.ok(
  not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
  ),
  'every table in public has row-level security turned on');

select tests.ok(
  not exists (
    select 1 from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'anon'
  ),
  'signed-out visitors hold no privilege on any table');

select tests.ok(
  not exists (
    select 1 from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'authenticated' and privilege_type in ('DELETE', 'TRUNCATE')
  ),
  'signed-in people hold no DELETE or TRUNCATE privilege on any table');

select tests.ok(
  not exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prosecdef
      and not exists (
        select 1 from unnest(coalesce(p.proconfig, '{}')) cfg where cfg like 'search_path=%'
      )
  ),
  'every security-definer function pins its search_path');

-- ---------------------------------------------------------------------------
-- 2. Signed-out visitors
-- ---------------------------------------------------------------------------

select tests.as_anon();
select tests.refused('select 1 from public.profiles', 'visitor cannot read profiles');
select tests.refused('select 1 from public.orgs', 'visitor cannot read orgs');
select tests.refused('select 1 from public.teams', 'visitor cannot read teams');
select tests.refused('select 1 from public.team_memberships', 'visitor cannot read memberships');
select tests.refused('select 1 from public.audit_log', 'visitor cannot read the audit log');
select tests.refused(
  $$select * from public.create_org_with_team('X', 'club', 'Y', 'wrestling')$$,
  'visitor cannot create an org');

-- ---------------------------------------------------------------------------
-- 3. Founding an org
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.refused(
  $$insert into public.orgs (name, kind, created_by) values ('Sneaky', 'club', '00000000-0000-0000-0000-00000000000a')$$,
  'an org cannot be inserted directly');
select tests.ok(
  (select count(*) from public.create_org_with_team('Org One', 'school', 'Team One', 'Wrestling')) = 1,
  'coach a founds Org One with Team One');

select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.ok(
  (select count(*) from public.create_org_with_team('Org Two', 'club', 'Team Two', 'wrestling')) = 1,
  'coach b founds Org Two with Team Two');

select tests.as_owner();
insert into tests.ids
  select 'org1', id from public.orgs where name = 'Org One'
  union all select 'org2', id from public.orgs where name = 'Org Two'
  union all select 'team1', id from public.teams where name = 'Team One'
  union all select 'team2', id from public.teams where name = 'Team Two';

select tests.ok(
  (select sport from public.teams where name = 'Team One') = 'wrestling',
  'the sport name is stored in lower case');
select tests.ok(
  exists (select 1 from public.org_admins where org_id = (select id from tests.ids where key = 'org1')
          and profile_id = '00000000-0000-0000-0000-00000000000a'),
  'the founder is the org admin');
select tests.ok(
  exists (select 1 from public.team_memberships where team_id = (select id from tests.ids where key = 'team1')
          and profile_id = '00000000-0000-0000-0000-00000000000a' and role = 'head_coach'),
  'the founder is the head coach');
select tests.ok(
  (select org_id from public.teams where name = 'Team One') = (select id from tests.ids where key = 'org1'),
  'the team belongs to the org');

-- ---------------------------------------------------------------------------
-- 4. Building Team One (as its head coach) and Team Three (as org admin)
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    select (select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
           p, r::public.team_role, '00000000-0000-0000-0000-00000000000a'
    from (values ('00000000-0000-0000-0000-00000000000c'::uuid, 'athlete'),
                 ('00000000-0000-0000-0000-00000000000d'::uuid, 'parent'),
                 ('00000000-0000-0000-0000-00000000000e'::uuid, 'assistant_coach')) v(p, r)$$,
  'head coach adds an athlete, a parent and an assistant coach');
select tests.allowed(
  $$insert into public.teams (org_id, name, sport, created_by)
    values ((select id from tests.ids where key = 'org1'), 'Team Three', 'wrestling', '00000000-0000-0000-0000-00000000000a')$$,
  'org admin creates a second team in the org');

select tests.as_owner();
insert into tests.ids select 'team3', id from public.teams where name = 'Team Three';

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team3'),
            '00000000-0000-0000-0000-000000000011', 'head_coach', '00000000-0000-0000-0000-00000000000a')$$,
  'org admin appoints a head coach for Team Three');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-00000000000b')$$,
  'a membership cannot be recorded as created by someone else');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team2'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-00000000000a')$$,
  'a membership cannot pair one org with another org''s team');

-- ---------------------------------------------------------------------------
-- 5. The cross-team test: coach b (Org Two) reaches nothing in Org One
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.ok(tests.count_rows($$select 1 from public.orgs where name = 'Org One'$$) = 0,
  'cross-team: cannot read the other org');
select tests.ok(tests.count_rows($$select 1 from public.teams where org_id = (select id from tests.ids where key = 'org1')$$) = 0,
  'cross-team: cannot read the other org''s teams');
select tests.ok(tests.count_rows($$select 1 from public.team_memberships where org_id = (select id from tests.ids where key = 'org1')$$) = 0,
  'cross-team: cannot read the other org''s roster');
select tests.ok(tests.count_rows($$select 1 from public.org_admins where org_id = (select id from tests.ids where key = 'org1')$$) = 0,
  'cross-team: cannot read the other org''s admins');
select tests.ok(tests.count_rows($$select 1 from public.audit_log where org_id = (select id from tests.ids where key = 'org1')$$) = 0,
  'cross-team: cannot read the other org''s audit log');
select tests.ok(tests.count_rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-00000000000c'$$) = 0,
  'cross-team: cannot read the profile of an athlete on another team');
select tests.ok(tests.count_rows($$select 1 from public.profiles$$) = 1,
  'cross-team: sees only their own profile');
select tests.changes_nothing(
  $$update public.teams set name = 'Taken over' where id = (select id from tests.ids where key = 'team1')$$,
  'cross-team: cannot rename the other team');
select tests.changes_nothing(
  $$update public.orgs set name = 'Taken over' where id = (select id from tests.ids where key = 'org1')$$,
  'cross-team: cannot rename the other org');
select tests.changes_nothing(
  $$update public.team_memberships set role = 'head_coach' where team_id = (select id from tests.ids where key = 'team1')$$,
  'cross-team: cannot change the other team''s roles');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '00000000-0000-0000-0000-00000000000b', 'head_coach', '00000000-0000-0000-0000-00000000000b')$$,
  'cross-team: cannot add themselves to the other team');
select tests.refused(
  $$insert into public.org_admins (org_id, profile_id, created_by)
    values ((select id from tests.ids where key = 'org1'), '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000b')$$,
  'cross-team: cannot make themselves an admin of the other org');
select tests.refused(
  $$insert into public.teams (org_id, name, sport, created_by)
    values ((select id from tests.ids where key = 'org1'), 'Planted', 'wrestling', '00000000-0000-0000-0000-00000000000b')$$,
  'cross-team: cannot create a team in the other org');
select tests.refused(
  $$insert into public.seasons (org_id, team_id, name, starts_on, ends_on, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            'Planted', '2027-11-01', '2028-03-01', '00000000-0000-0000-0000-00000000000b')$$,
  'cross-team: cannot create a season for the other team');

-- ---------------------------------------------------------------------------
-- 6. An outsider with no team
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000f');
select tests.ok(tests.count_rows('select 1 from public.orgs') = 0, 'outsider sees no orgs');
select tests.ok(tests.count_rows('select 1 from public.teams') = 0, 'outsider sees no teams');
select tests.ok(tests.count_rows('select 1 from public.team_memberships') = 0, 'outsider sees no memberships');
select tests.ok(tests.count_rows('select 1 from public.profiles') = 1, 'outsider sees only their own profile');
select tests.ok(tests.count_rows('select 1 from public.audit_log') = 0, 'outsider sees no audit records');

-- ---------------------------------------------------------------------------
-- 7. An athlete
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(tests.count_rows('select 1 from public.teams') = 1, 'athlete sees their own team and no other');
select tests.ok(tests.count_rows('select 1 from public.team_memberships') = 4, 'athlete sees the four people on their team');
select tests.ok(tests.count_rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-00000000000a'$$) = 1,
  'athlete can see their coach''s profile');
select tests.ok(tests.count_rows($$select 1 from public.profiles where id = '00000000-0000-0000-0000-000000000011'$$) = 0,
  'athlete cannot see the profile of a coach on a team they are not on');
select tests.ok(tests.count_rows('select 1 from public.audit_log') = 0, 'athlete cannot read the audit log');
select tests.ok(tests.count_rows('select 1 from public.org_admins') = 0, 'athlete cannot list org admins');
select tests.changes_nothing(
  $$update public.team_memberships set role = 'head_coach' where profile_id = '00000000-0000-0000-0000-00000000000c'$$,
  'athlete cannot promote themselves');
select tests.changes_nothing($$update public.teams set name = 'Mine now'$$, 'athlete cannot rename the team');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-00000000000c')$$,
  'athlete cannot add someone to the team');
select tests.refused(
  $$insert into public.org_admins (org_id, profile_id, created_by)
    values ((select id from tests.ids where key = 'org1'), '00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-00000000000c')$$,
  'athlete cannot make themselves an org admin');
select tests.allowed(
  $$update public.profiles set full_name = 'Casey Example' where id = '00000000-0000-0000-0000-00000000000c'$$,
  'a person can change their own name');
select tests.changes_nothing(
  $$update public.profiles set full_name = 'Vandal' where id = '00000000-0000-0000-0000-00000000000a'$$,
  'a person cannot change someone else''s name');
select tests.refused(
  $$update public.profiles set deleted_at = now() where id = '00000000-0000-0000-0000-00000000000c'$$,
  'a person cannot mark their own profile deleted');

-- ---------------------------------------------------------------------------
-- 8. A parent sees the same team view as an athlete in Phase 0
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000d');
select tests.ok(tests.count_rows('select 1 from public.teams') = 1, 'parent sees their own team and no other');
select tests.changes_nothing($$update public.teams set name = 'Parent takeover'$$, 'parent cannot rename the team');

-- ---------------------------------------------------------------------------
-- 9. An assistant coach
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000e');
select tests.allowed(
  $$insert into public.seasons (org_id, team_id, name, starts_on, ends_on, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '2027-28', '2027-11-01', '2028-03-01', '00000000-0000-0000-0000-00000000000e')$$,
  'assistant coach can create a season');
select tests.refused(
  $$insert into public.seasons (org_id, team_id, name, starts_on, ends_on, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            'Backwards', '2028-03-01', '2027-11-01', '00000000-0000-0000-0000-00000000000e')$$,
  'a season cannot end before it starts');
select tests.changes_nothing($$update public.teams set name = 'Assistant takeover'$$, 'assistant coach cannot rename the team');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-00000000000e')$$,
  'assistant coach cannot add someone to the team');
select tests.changes_nothing(
  $$update public.team_memberships set role = 'head_coach' where profile_id = '00000000-0000-0000-0000-00000000000e'$$,
  'assistant coach cannot promote themselves');

-- ---------------------------------------------------------------------------
-- 10. A head coach who is not an org admin: the team belongs to the org
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-000000000011');
select tests.ok(tests.count_rows('select 1 from public.teams') = 1, 'head coach sees only their own team in the org');
select tests.allowed(
  $$update public.teams set name = 'Team Three JV' where id = (select id from tests.ids where key = 'team3')$$,
  'head coach can rename their team');
select tests.refused(
  $$update public.teams set deleted_at = now() where id = (select id from tests.ids where key = 'team3')$$,
  'head coach cannot retire the team');
select tests.refused(
  $$update public.teams set org_id = (select id from tests.ids where key = 'org2') where id = (select id from tests.ids where key = 'team3')$$,
  'head coach cannot move the team to another org');
select tests.refused(
  $$insert into public.teams (org_id, name, sport, created_by)
    values ((select id from tests.ids where key = 'org1'), 'Side team', 'wrestling', '00000000-0000-0000-0000-000000000011')$$,
  'head coach cannot create a new team in the org');
select tests.changes_nothing(
  $$update public.orgs set name = 'Coach owns this'$$,
  'head coach cannot rename the org');
select tests.ok(tests.count_rows('select 1 from public.audit_log') = 0, 'head coach cannot read the audit log');
select tests.allowed(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team3'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-000000000011')$$,
  'head coach can add an athlete to their own team');
select tests.refused(
  $$insert into public.team_memberships (org_id, team_id, profile_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'),
            '00000000-0000-0000-0000-00000000000f', 'athlete', '00000000-0000-0000-0000-000000000011')$$,
  'head coach cannot add someone to a different team in the same org');

-- ---------------------------------------------------------------------------
-- 11. Org admin
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.ok(tests.count_rows('select 1 from public.teams') = 2, 'org admin sees both teams in the org');
select tests.ok(tests.count_rows('select 1 from public.audit_log') > 0, 'org admin can read the org''s audit log');
select tests.ok(
  tests.count_rows($$select 1 from public.audit_log where org_id <> (select id from tests.ids where key = 'org1')$$) = 0,
  'org admin sees audit records for their own org only');
select tests.ok(
  tests.count_rows($$select 1 from public.audit_log where target_table = 'team_memberships' and action = 'insert'
                     and actor_id = '00000000-0000-0000-0000-00000000000a'$$) >= 4,
  'adding people to a team is recorded with who did it');
select tests.ok(
  tests.count_rows($$select 1 from public.audit_log where target_table = 'teams' and action = 'update'
                     and actor_id = '00000000-0000-0000-0000-000000000011'$$) = 1,
  'renaming a team is recorded with who did it');
select tests.refused(
  $$update public.org_admins set deleted_at = now() where org_id = (select id from tests.ids where key = 'org1')$$,
  'the last org admin cannot be removed');
select tests.allowed(
  $$insert into public.org_admins (org_id, profile_id, created_by)
    values ((select id from tests.ids where key = 'org1'), '00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-00000000000a')$$,
  'org admin can add a second admin');
select tests.allowed(
  $$update public.org_admins set deleted_at = now()
    where org_id = (select id from tests.ids where key = 'org1') and profile_id = '00000000-0000-0000-0000-00000000000e'$$,
  'with two admins, one can be removed');
select tests.allowed(
  $$update public.teams set deleted_at = now() where id = (select id from tests.ids where key = 'team3')$$,
  'org admin can retire a team');

-- ---------------------------------------------------------------------------
-- 12. Removing someone ends their access at once
-- ---------------------------------------------------------------------------

select tests.allowed(
  $$update public.team_memberships set status = 'removed'
    where team_id = (select id from tests.ids where key = 'team1') and profile_id = '00000000-0000-0000-0000-00000000000c'$$,
  'head coach removes the athlete');
select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(tests.count_rows('select 1 from public.teams') = 0, 'a removed athlete no longer sees the team');
select tests.ok(tests.count_rows($$select 1 from public.team_memberships where profile_id <> '00000000-0000-0000-0000-00000000000c'$$) = 0,
  'a removed athlete no longer sees the roster');
select tests.ok(tests.count_rows('select 1 from public.profiles') = 1, 'a removed athlete sees only their own profile');

-- ---------------------------------------------------------------------------
-- 13. No hard deletes, and the audit log cannot be altered, by anyone
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.refused('delete from public.team_memberships', 'org admin cannot hard-delete memberships');
select tests.refused('delete from public.teams', 'org admin cannot hard-delete teams');
select tests.refused('delete from public.orgs', 'org admin cannot hard-delete the org');
select tests.refused(
  $$insert into public.audit_log (action, target_table, target_id) values ('forged', 'teams', 'x')$$,
  'nobody can write to the audit log directly');
select tests.refused($$update public.audit_log set action = 'edited'$$, 'org admin cannot edit the audit log');
select tests.refused('delete from public.audit_log', 'org admin cannot delete from the audit log');

select tests.as_owner();
select tests.refused('delete from public.teams', 'even the database owner cannot hard-delete a team');
select tests.refused('delete from public.profiles', 'even the database owner cannot hard-delete a profile');
select tests.refused($$update public.audit_log set action = 'edited'$$, 'even the database owner cannot edit the audit log');
select tests.refused('delete from public.audit_log', 'even the database owner cannot delete from the audit log');
select tests.refused('truncate public.audit_log', 'even the database owner cannot empty the audit log');
select tests.refused(
  $$update public.teams set org_id = (select id from tests.ids where key = 'org2') where id = (select id from tests.ids where key = 'team1')$$,
  'even the database owner cannot move a team to another org');
select tests.refused(
  $$update public.team_memberships set profile_id = '00000000-0000-0000-0000-00000000000f'
    where profile_id = '00000000-0000-0000-0000-00000000000d'$$,
  'a membership cannot be handed to a different person');

rollback;
