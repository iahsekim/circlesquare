-- Small assertion helpers for the access tests. Each passing check prints
-- "ok - <name>". A failing check raises, which stops the run.

create schema tests;
grant usage on schema tests to anon, authenticated, service_role;

-- Act as a signed-in person.
create function tests.as_user(p_id uuid)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- Act as a signed-out visitor.
create function tests.as_anon()
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('role', 'anon', true);
end;
$$;

-- Go back to the database owner (used for set-up only).
create function tests.as_owner()
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('role', session_user::text, true);
end;
$$;

create function tests.ok(p_condition boolean, p_name text)
returns void
language plpgsql
as $$
begin
  if p_condition is not true then
    raise exception 'FAILED - %', p_name;
  end if;
  raise notice 'ok - %', p_name;
end;
$$;

-- Number of rows the current role gets back from a query.
create function tests.count_rows(p_sql text)
returns bigint
language plpgsql
as $$
declare
  n bigint;
begin
  execute format('select count(*) from (%s) q', p_sql) into n;
  return n;
end;
$$;

-- Passes when the statement is refused with an error.
create function tests.refused(p_sql text, p_name text)
returns void
language plpgsql
as $$
begin
  begin
    execute p_sql;
  exception when others then
    raise notice 'ok - % (refused: %)', p_name, sqlerrm;
    return;
  end;
  raise exception 'FAILED - % (the statement was allowed)', p_name;
end;
$$;

-- Passes when the statement runs but changes no rows (row-level security
-- hides the row instead of raising).
create function tests.changes_nothing(p_sql text, p_name text)
returns void
language plpgsql
as $$
declare
  n bigint;
begin
  begin
    execute p_sql;
    get diagnostics n = row_count;
  exception when others then
    raise notice 'ok - % (refused: %)', p_name, sqlerrm;
    return;
  end;
  if n <> 0 then
    raise exception 'FAILED - % (% rows changed)', p_name, n;
  end if;
  raise notice 'ok - %', p_name;
end;
$$;

-- Passes when the statement runs and changes at least one row.
create function tests.allowed(p_sql text, p_name text)
returns void
language plpgsql
as $$
declare
  n bigint;
begin
  execute p_sql;
  get diagnostics n = row_count;
  if n = 0 then
    raise exception 'FAILED - % (no rows changed)', p_name;
  end if;
  raise notice 'ok - %', p_name;
end;
$$;

grant execute on all functions in schema tests to anon, authenticated, service_role;
