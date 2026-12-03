-- Access tests for the age gate, team invites, parent links and consents.
-- Run with scripts/db-test.sh. One transaction, rolled back. Everyone here
-- is made up.

begin;

-- People
--   a = adult coach, founds Org One / Team One     b = adult coach, founds Org Two
--   c = athlete aged 15                            m = second athlete aged 15
--   z = athlete aged 19                            p = adult parent of c
--   q = adult stranger                             u1..u6 = accounts with no age yet
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"birth_date":"1985-01-01"}'),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test', jsonb_build_object('birth_date', to_char(current_date - interval '15 years 2 months', 'YYYY-MM-DD'))),
  ('00000000-0000-0000-0000-0000000000a1', 'm@example.test', jsonb_build_object('birth_date', to_char(current_date - interval '15 years 2 months', 'YYYY-MM-DD'))),
  ('00000000-0000-0000-0000-0000000000a2', 'z@example.test', jsonb_build_object('birth_date', to_char(current_date - interval '19 years', 'YYYY-MM-DD'))),
  ('00000000-0000-0000-0000-0000000000a3', 'p@example.test', '{"birth_date":"1980-06-15"}'),
  ('00000000-0000-0000-0000-0000000000a4', 'q@example.test', '{"birth_date":"1980-06-15"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'u1@example.test', null),
  ('00000000-0000-0000-0000-0000000000b2', 'u2@example.test', '{}'),
  ('00000000-0000-0000-0000-0000000000b3', 'u3@example.test', '{"birth_date":"not-a-date"}'),
  ('00000000-0000-0000-0000-0000000000b4', 'u4@example.test', '{"birth_date":"2999-01-01"}'),
  ('00000000-0000-0000-0000-0000000000b5', 'u5@example.test', '{"birth_date":"2020-13-45"}'),
  ('00000000-0000-0000-0000-0000000000b6', 'u6@example.test', null);

create table tests.ids (key text primary key, id uuid not null);
create table tests.codes (key text primary key, code text not null);
grant select on tests.ids, tests.codes to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. Age at sign-up
-- ---------------------------------------------------------------------------

select tests.refused(
  format($$insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000000c1', 'k@example.test', '{"birth_date":"%s"}')$$,
         to_char(current_date - interval '12 years 11 months', 'YYYY-MM-DD')),
  'a 12-year-old cannot create an account');
select tests.ok(
  not exists (select 1 from auth.users where email = 'k@example.test')
  and not exists (select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000c1'),
  'nothing is kept for the refused 12-year-old');

select tests.ok(
  (select birth_date is not null and adult_confirmed_at is null from public.profiles where id = '00000000-0000-0000-0000-00000000000c'),
  'a 15-year-old''s birth date is kept');
select tests.ok(
  (select birth_date is null and adult_confirmed_at is not null from public.profiles where id = '00000000-0000-0000-0000-00000000000a'),
  'an adult''s birth date is not kept, only that they are an adult');
select tests.ok(
  (select count(*) from public.profiles where id::text like '00000000-0000-0000-0000-0000000000b%'
     and birth_date is null and adult_confirmed_at is null and underage_blocked_at is null) = 6,
  'a missing, malformed, impossible or future birth date leaves the age unknown');

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(public.my_age_status() = 'minor', 'a 15-year-old is a minor');
select tests.as_user('00000000-0000-0000-0000-0000000000a2');
select tests.ok(public.my_age_status() = 'adult', 'a 19-year-old is an adult');
select tests.as_user('00000000-0000-0000-0000-0000000000b1');
select tests.ok(public.my_age_status() = 'unknown', 'an account with no birth date has unknown age');
select tests.as_anon();
select tests.refused('select public.my_age_status()', 'a visitor cannot ask for an age status');

-- ---------------------------------------------------------------------------
-- 2. Setting age after sign-up, including the exact birthdays
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-0000000000b1');
select tests.refused(format($$select public.set_my_age('%s')$$, current_date + 1), 'a future birth date is refused');
select tests.refused($$select public.set_my_age('1850-01-01')$$, 'an impossible birth date is refused');
select tests.refused($$select public.set_my_age(null)$$, 'an empty birth date is refused');
select tests.ok(
  public.set_my_age(((now() at time zone 'utc')::date - interval '13 years' + interval '1 day')::date) = 'under_13',
  'one day short of 13 is under 13');
select tests.ok(public.my_age_status() = 'under_13', 'the under-13 result sticks');
select tests.refused($$select public.set_my_age('1980-01-01')$$, 'an under-13 account cannot try again with another date');

select tests.as_user('00000000-0000-0000-0000-0000000000b2');
select tests.ok(
  public.set_my_age(((now() at time zone 'utc')::date - interval '13 years')::date) = 'minor',
  'on the 13th birthday a person is allowed in as a minor');
select tests.refused($$select public.set_my_age('1980-01-01')$$, 'an age cannot be set twice');

select tests.as_user('00000000-0000-0000-0000-0000000000b3');
select tests.ok(
  public.set_my_age(((now() at time zone 'utc')::date - interval '18 years' + interval '1 day')::date) = 'minor',
  'one day short of 18 is a minor');

select tests.as_user('00000000-0000-0000-0000-0000000000b4');
select tests.ok(
  public.set_my_age(((now() at time zone 'utc')::date - interval '18 years')::date) = 'adult',
  'on the 18th birthday a person is an adult');

select tests.as_owner();
select tests.ok(
  (select birth_date is null and underage_blocked_at is not null from public.profiles where id = '00000000-0000-0000-0000-0000000000b1'),
  'no birth date is kept for the under-13 account, and it is flagged');
select tests.ok(
  (select birth_date is null and adult_confirmed_at is not null from public.profiles where id = '00000000-0000-0000-0000-0000000000b4'),
  'no birth date is kept for the new adult');

-- ---------------------------------------------------------------------------
-- 3. Birth dates are private and cannot be edited
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.refused('select birth_date from public.profiles', 'nobody reads birth dates through the API, not even their own');
select tests.refused('select * from public.profiles', 'selecting every profile column is refused');
select tests.ok(tests.count_rows('select id, full_name from public.profiles') = 1, 'names are still readable');
select tests.refused(
  $$update public.profiles set birth_date = '1990-01-01' where id = '00000000-0000-0000-0000-00000000000c'$$,
  'a minor cannot edit their birth date to become an adult');
select tests.refused(
  $$update public.profiles set adult_confirmed_at = now() where id = '00000000-0000-0000-0000-00000000000c'$$,
  'a minor cannot mark themselves an adult');
select tests.as_user('00000000-0000-0000-0000-0000000000b1');
select tests.refused(
  $$update public.profiles set underage_blocked_at = null where id = '00000000-0000-0000-0000-0000000000b1'$$,
  'an under-13 account cannot clear its own flag');

-- ---------------------------------------------------------------------------
-- 4. Founding and adding teams
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.refused($$select * from public.create_org_with_team('Kid Org', 'club', 'T', 'wrestling')$$, 'a minor cannot found an org');
select tests.as_user('00000000-0000-0000-0000-0000000000b6');
select tests.refused($$select * from public.create_org_with_team('Unknown Org', 'club', 'T', 'wrestling')$$, 'an account of unknown age cannot found an org');

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.ok((select count(*) from public.create_org_with_team('Org One', 'school', 'Team One', 'Wrestling')) = 1, 'adult a founds Org One');
select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.ok((select count(*) from public.create_org_with_team('Org Two', 'club', 'Team Two', 'wrestling')) = 1, 'adult b founds Org Two');

select tests.as_owner();
insert into tests.ids
  select 'org1', id from public.orgs where name = 'Org One'
  union all select 'org2', id from public.orgs where name = 'Org Two'
  union all select 'team1', id from public.teams where name = 'Team One'
  union all select 'team2', id from public.teams where name = 'Team Two';

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.ok(
  public.create_team_in_org((select id from tests.ids where key = 'org1'), ' Team One JV ', 'Wrestling') is not null,
  'an org admin adds a second team to the same org');
select tests.ok(tests.count_rows('select 1 from public.orgs') = 1, 'adding a team did not create another org');
select tests.ok(
  tests.count_rows($$select 1 from public.team_memberships tm join public.teams t on t.id = tm.team_id
                     where t.name = 'Team One JV' and tm.role = 'head_coach' and tm.profile_id = '00000000-0000-0000-0000-00000000000a'$$) = 1,
  'the admin who added the team is its head coach');
select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.refused(
  $$select public.create_team_in_org((select id from tests.ids where key = 'org1'), 'Planted', 'wrestling')$$,
  'cross-team: an admin of another org cannot add a team here');
select tests.as_anon();
select tests.refused(
  $$select public.create_team_in_org((select id from tests.ids where key = 'org1'), 'Planted', 'wrestling')$$,
  'a visitor cannot add a team');

select tests.as_user('00000000-0000-0000-0000-0000000000a4');
select tests.ok((select count(*) from public.create_org_with_team('Q1', 'club', 'T', 'w')) = 1, 'first org today');
select tests.ok((select count(*) from public.create_org_with_team('Q2', 'club', 'T', 'w')) = 1, 'second org today');
select tests.ok((select count(*) from public.create_org_with_team('Q3', 'club', 'T', 'w')) = 1, 'third org today');
select tests.refused($$select * from public.create_org_with_team('Q4', 'club', 'T', 'w')$$, 'a fourth org in one day is refused');

-- ---------------------------------------------------------------------------
-- 5. Team invites
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  $$insert into public.invites (org_id, team_id, role, created_by)
    select (select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'), r::public.team_role,
           '00000000-0000-0000-0000-00000000000a'
    from (values ('athlete'), ('parent'), ('assistant_coach')) v(r)$$,
  'head coach creates athlete, parent and assistant coach invites');
select tests.allowed(
  $$insert into public.invites (org_id, team_id, role, max_uses, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'), 'photographer', 1,
            '00000000-0000-0000-0000-00000000000a')$$,
  'head coach creates a single-use invite');
select tests.refused(
  $$insert into public.invites (org_id, team_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'), 'head_coach',
            '00000000-0000-0000-0000-00000000000a')$$,
  'nobody can be invited as head coach by link');
select tests.refused(
  $$insert into public.invites (org_id, team_id, role, code, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'), 'athlete', 'EASY',
            '00000000-0000-0000-0000-00000000000a')$$,
  'an invite code cannot be chosen by hand');
select tests.refused($$update public.invites set code = 'EASY'$$, 'an invite code cannot be changed');
select tests.refused($$update public.invites set use_count = 0$$, 'the use count cannot be reset');

select tests.as_owner();
insert into tests.codes select role::text, code from public.invites where team_id = (select id from tests.ids where key = 'team1');
select tests.ok((select bool_and(code ~ '^[0-9A-F]{12}$') from tests.codes), 'codes are 12 random characters');

select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.ok(tests.count_rows('select 1 from public.invites') = 0, 'cross-team: another coach cannot read these invites');
select tests.changes_nothing($$update public.invites set revoked_at = now()$$, 'cross-team: another coach cannot revoke these invites');
select tests.refused(
  $$insert into public.invites (org_id, team_id, role, created_by)
    values ((select id from tests.ids where key = 'org1'), (select id from tests.ids where key = 'team1'), 'assistant_coach',
            '00000000-0000-0000-0000-00000000000b')$$,
  'cross-team: another coach cannot create an invite for this team');

select tests.as_anon();
select tests.refused($$select * from public.preview_invite('ANYTHING')$$, 'a visitor cannot look up an invite');
select tests.refused($$select public.accept_invite('ANYTHING')$$, 'a visitor cannot accept an invite');

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(
  tests.count_rows(format($$select 1 from public.preview_invite(' %s ') where team_name = 'Team One' and role = 'athlete'$$,
                          lower((select code from tests.codes where key = 'athlete')))) = 1,
  'a signed-in person sees the team and role before joining, in any letter case');
select tests.ok(tests.count_rows($$select 1 from public.preview_invite('000000000000')$$) = 0, 'a wrong code shows nothing');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'parent')),
  'a minor cannot join as a parent');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'assistant_coach')),
  'a minor cannot join as a coach');
select tests.ok(public.accept_invite((select code from tests.codes where key = 'athlete')) is not null, 'a 15-year-old joins as an athlete');
select tests.ok(public.accept_invite((select code from tests.codes where key = 'athlete')) is not null, 'accepting the same invite twice is harmless');
select tests.ok(tests.count_rows('select 1 from public.teams') = 1, 'the new athlete sees the team');
select tests.ok(tests.count_rows('select 1 from public.invites') = 0, 'an athlete cannot read invite codes');

select tests.as_owner();
select tests.ok(
  (select count(*) from public.team_memberships where profile_id = '00000000-0000-0000-0000-00000000000c' and role = 'athlete') = 1,
  'joining twice made one membership');
select tests.ok((select use_count from public.invites where code = (select code from tests.codes where key = 'athlete')) = 1,
  'joining twice counted one use');

select tests.as_user('00000000-0000-0000-0000-0000000000b6');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'athlete')),
  'an account of unknown age cannot join a team');
select tests.as_user('00000000-0000-0000-0000-0000000000b1');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'athlete')),
  'an under-13 account cannot join a team');

select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.ok(public.accept_invite((select code from tests.codes where key = 'parent')) is not null, 'an adult joins as a parent');
select tests.ok(public.accept_invite((select code from tests.codes where key = 'photographer')) is not null, 'the single-use invite works once');
select tests.as_user('00000000-0000-0000-0000-0000000000a4');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'photographer')),
  'the single-use invite does not work a second time');

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  format($$update public.invites set revoked_at = now() where code = '%s'$$, (select code from tests.codes where key = 'assistant_coach')),
  'head coach revokes an invite');
select tests.as_user('00000000-0000-0000-0000-0000000000a4');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'assistant_coach')),
  'a revoked invite is refused');
select tests.ok(
  tests.count_rows(format($$select 1 from public.preview_invite('%s')$$, (select code from tests.codes where key = 'assistant_coach'))) = 0,
  'a revoked invite shows nothing');

select tests.as_owner();
update public.invites set expires_at = now() - interval '1 minute' where code = (select code from tests.codes where key = 'athlete');
select tests.as_user('00000000-0000-0000-0000-0000000000a1');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'athlete')),
  'an expired invite is refused');
select tests.as_owner();
update public.invites set expires_at = now() + interval '1 day' where code = (select code from tests.codes where key = 'athlete');
select tests.as_user('00000000-0000-0000-0000-0000000000a2');
select tests.ok(public.accept_invite((select code from tests.codes where key = 'athlete')) is not null, 'a 19-year-old joins as an athlete');

-- ---------------------------------------------------------------------------
-- 6. Parent links
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'C@example.test')$$,
  'an athlete cannot name their own email as the parent');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'not an email')$$,
  'a parent invite needs a real email address');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-0000000000a2', 'p@example.test')$$,
  'an athlete cannot add a parent for a teammate');

create temp table t_c_code on commit drop as select public.invite_guardian('00000000-0000-0000-0000-00000000000c', ' P@Example.test ') as code;
select tests.ok((select code ~ '^[0-9A-F]{12}$' from t_c_code), 'the athlete names a parent email and gets a code to pass on');
select tests.refused('select code from public.guardianships', 'the parent code is not readable through the API');
select tests.refused('select invite_email from public.guardianships', 'the invited email is not readable through the API');
select tests.ok(tests.count_rows($$select 1 from public.guardianships where status = 'pending'$$) = 1, 'the athlete sees the pending link');
select tests.refused(
  $$insert into public.guardianships (athlete_id, guardian_id, invite_email, status, verified_at, created_by)
    values ('00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-0000000000a4', 'q@example.test', 'verified', now(),
            '00000000-0000-0000-0000-00000000000c')$$,
  'a parent link cannot be inserted directly');
select tests.refused($$update public.guardianships set status = 'verified'$$, 'a parent link cannot be marked verified directly');

select tests.as_owner();
grant select on t_c_code to authenticated;

select tests.as_user('00000000-0000-0000-0000-0000000000a4');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_c_code)),
  'an adult signed in with a different email cannot claim the parent link');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'q@example.test')$$,
  'a stranger cannot add themselves as a parent');
select tests.as_user('00000000-0000-0000-0000-0000000000a1');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_c_code)),
  'a minor cannot be linked as a parent');
select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_c_code)),
  'an athlete cannot accept their own parent invite');

select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.refused($$select public.record_consent('guardian_consent', '2026-12', '00000000-0000-0000-0000-00000000000c')$$,
  'an unverified parent cannot consent for the athlete');
select tests.ok(public.accept_guardian_invite(lower((select code from t_c_code))) is not null,
  'the parent, signed in with the named email, is verified');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_c_code)),
  'a parent code works once');
select tests.ok(tests.count_rows($$select 1 from public.guardianships where status = 'verified'$$) = 1, 'the parent sees the verified link');
select tests.ok(
  public.record_consent('guardian_consent', '2026-12', '00000000-0000-0000-0000-00000000000c') is not null,
  'a verified parent gives consent for the athlete');
select tests.refused($$select public.record_consent('guardian_consent', '2026-12', '00000000-0000-0000-0000-0000000000a1')$$,
  'a parent cannot consent for someone else''s child');
select tests.refused($$select public.record_consent('guardian_consent', '2026-12')$$,
  'nobody gives guardian consent for themselves');

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.refused(
  $$select public.revoke_guardianship((select id from public.guardianships where status = 'verified'))$$,
  'a minor cannot remove their own verified parent');
select tests.as_user('00000000-0000-0000-0000-0000000000a4');
select tests.ok(tests.count_rows('select 1 from public.guardianships') = 0, 'a stranger sees no parent links');
select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.ok(tests.count_rows('select 1 from public.guardianships') = 0, 'cross-team: another coach sees no parent links');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'b2@example.test')$$,
  'cross-team: another coach cannot add a parent for this athlete');
select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.ok(tests.count_rows('select 1 from public.guardianships') = 1, 'the athlete''s coach sees the parent link');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-0000000000a1', 'p@example.test')$$,
  'a coach cannot add a parent for an athlete who is not on their team');

-- The coach adds a parent for the 19-year-old on the team; the parent accepts.
create temp table t_z_code on commit drop as select public.invite_guardian('00000000-0000-0000-0000-0000000000a2', 'p@example.test') as code;
select tests.as_owner();
grant select on t_z_code to authenticated;
select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.ok(public.accept_guardian_invite((select code from t_z_code)) is not null, 'a coach-started parent link is verified by the parent');
select tests.as_user('00000000-0000-0000-0000-0000000000a2');
select tests.allowed(
  $$select public.revoke_guardianship((select id from public.guardianships where status = 'verified'))$$,
  'an adult athlete can remove their own parent link');
select tests.ok(tests.count_rows($$select 1 from public.guardianships where status = 'revoked'$$) = 1, 'the link shows as removed');

-- The parent removes their own link to the 15-year-old; consent stops working.
select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.allowed(
  $$select public.revoke_guardianship((select id from public.guardianships where status = 'verified'))$$,
  'a parent can remove their own link');
select tests.refused($$select public.record_consent('guardian_consent', '2026-12', '00000000-0000-0000-0000-00000000000c')$$,
  'after the link is removed the former parent cannot consent');
select tests.refused(
  $$select public.revoke_guardianship((select id from public.guardianships where athlete_id = '00000000-0000-0000-0000-00000000000c' limit 1))$$,
  'a removed link cannot be removed again');

-- A minor may cancel an invite they sent that nobody has accepted yet.
select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'typo@example.test') is not null, 'the athlete sends another parent invite');
select tests.allowed(
  $$select public.revoke_guardianship((select id from public.guardianships where status = 'pending'))$$,
  'a minor can cancel their own unanswered invite');

-- The coach can end a parent link for an athlete on their team.
create temp table t_c2_code on commit drop as select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'p@example.test') as code;
select tests.as_owner();
grant select on t_c2_code to authenticated;
select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.ok(public.accept_guardian_invite((select code from t_c2_code)) is not null, 'the parent is linked again');
select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.refused(
  $$select public.revoke_guardianship((select id from public.guardianships limit 1))$$,
  'cross-team: another coach cannot remove a parent link');
select tests.as_owner();
insert into tests.ids select 'link', id from public.guardianships
  where athlete_id = '00000000-0000-0000-0000-00000000000c' and status = 'verified';
select tests.as_user('00000000-0000-0000-0000-00000000000b');
select tests.refused(
  $$select public.revoke_guardianship((select id from tests.ids where key = 'link'))$$,
  'cross-team: another coach cannot remove a parent link even with its id');
select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  $$select public.revoke_guardianship((select id from tests.ids where key = 'link'))$$,
  'the athlete''s coach can remove a parent link');

-- A minor whose own email was named still cannot become a parent.
select tests.as_user('00000000-0000-0000-0000-00000000000c');
create temp table t_m_code on commit drop as select public.invite_guardian('00000000-0000-0000-0000-00000000000c', 'm@example.test') as code;
select tests.as_owner();
grant select on t_m_code to authenticated;
select tests.as_user('00000000-0000-0000-0000-0000000000a1');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_m_code)),
  'a minor cannot be linked as a parent even when the invite names their email');
select tests.as_user('00000000-0000-0000-0000-0000000000b6');
select tests.refused(format($$select public.accept_guardian_invite('%s')$$, (select code from t_m_code)),
  'an account of unknown age cannot be linked as a parent');

-- Too many unanswered invites are refused.
select tests.as_user('00000000-0000-0000-0000-0000000000a1');
select tests.ok(
  (select count(public.invite_guardian('00000000-0000-0000-0000-0000000000a1', 'g' || n || '@example.test')) from generate_series(1, 5) n) = 5,
  'five parent invites can wait at once');
select tests.refused(
  $$select public.invite_guardian('00000000-0000-0000-0000-0000000000a1', 'g6@example.test')$$,
  'a sixth waiting parent invite is refused');

select tests.as_owner();
select tests.refused('delete from public.guardianships', 'even the database owner cannot hard-delete a parent link');
select tests.ok(
  (select count(*) from public.audit_log where action in ('guardian_invited', 'guardian_verified', 'guardian_revoked') and actor_id is not null) >= 12,
  'parent link invites, verifications and removals are in the audit log');

-- ---------------------------------------------------------------------------
-- 7. Consent records
-- ---------------------------------------------------------------------------

select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(public.record_consent('terms', '2026-12') is not null, 'a person accepts the terms for themselves');
select tests.ok(public.record_consent('privacy', '2026-12') is not null, 'a person accepts the privacy notice for themselves');
select tests.refused($$select public.record_consent('terms', '2026-12', '00000000-0000-0000-0000-00000000000a')$$,
  'a person cannot accept terms for someone else');
select tests.refused($$select public.record_consent('marketing', '2026-12')$$, 'an unknown kind of consent is refused');
select tests.refused($$select public.record_consent('terms', '')$$, 'a consent needs a version');
select tests.refused(
  $$insert into public.consents (profile_id, given_by, kind, version)
    values ('00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-00000000000c', 'terms', 'x')$$,
  'a consent cannot be inserted directly');
select tests.ok(tests.count_rows('select 1 from public.consents') = 3, 'the athlete sees their own consents and the one given for them');
select tests.as_user('00000000-0000-0000-0000-0000000000a3');
select tests.ok(tests.count_rows('select 1 from public.consents') = 1, 'the parent sees the consent they gave');
select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.ok(tests.count_rows('select 1 from public.consents') = 0, 'a coach does not read consent records');
select tests.as_anon();
select tests.refused('select 1 from public.consents', 'a visitor cannot read consents');
select tests.refused($$select public.record_consent('terms', '2026-12')$$, 'a visitor cannot record a consent');
select tests.as_owner();
select tests.refused($$update public.consents set version = 'changed'$$, 'even the database owner cannot edit a consent');
select tests.refused('delete from public.consents', 'even the database owner cannot delete a consent');
select tests.refused('truncate public.consents', 'even the database owner cannot empty the consents');

-- ---------------------------------------------------------------------------
-- 8. Structure, and a retired team disappears for its members
-- ---------------------------------------------------------------------------

select tests.ok(
  not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
  ),
  'every table in public still has row-level security turned on');
select tests.ok(
  not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon')
  and not exists (select 1 from information_schema.role_column_grants where table_schema = 'public' and grantee = 'anon'),
  'signed-out visitors still hold no privilege on any table or column');
select tests.ok(
  not exists (
    select 1 from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'authenticated' and privilege_type in ('DELETE', 'TRUNCATE')
  ),
  'signed-in people still hold no DELETE or TRUNCATE privilege');
select tests.ok(
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prosecdef
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) cfg where cfg like 'search_path=%')
  ),
  'every security-definer function still pins its search_path');
select tests.ok(
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
  ),
  'signed-out visitors can call no function in public');

select tests.as_user('00000000-0000-0000-0000-00000000000a');
select tests.allowed(
  $$update public.teams set deleted_at = now() where id = (select id from tests.ids where key = 'team1')$$,
  'the org admin retires Team One');
select tests.ok(tests.count_rows($$select 1 from public.teams where name = 'Team One'$$) = 1, 'the org admin still sees the retired team');
select tests.as_user('00000000-0000-0000-0000-00000000000c');
select tests.ok(tests.count_rows('select 1 from public.teams') = 0, 'a retired team disappears for its members');
select tests.as_user('00000000-0000-0000-0000-0000000000a1');
select tests.refused(format($$select public.accept_invite('%s')$$, (select code from tests.codes where key = 'athlete')),
  'an invite to a retired team is refused');

rollback;
