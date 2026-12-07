-- SmartScroller: extra safety settings for the database. Safe to run more than once.
-- Paste into Supabase > SQL Editor > New query, then press Run.
-- It changes no data and doesn't sign anyone out.

-- 1. Visitors who aren't signed in only need two things: the "spots left" number and joining the waitlist.
--    Take away everything else they could reach (the row rules already block them; this is a second lock).
revoke all on public.profiles, public.user_state from anon;
revoke all on public.waitlist from anon, authenticated;

-- 2. Stop one account from filling the free database with junk (limits are far above normal use).
alter table public.user_state add column if not exists review jsonb not null default '{}';
alter table public.user_state add column if not exists activity jsonb not null default '{}';
alter table public.user_state add column if not exists watch jsonb not null default '{}';
alter table public.user_state add column if not exists gami jsonb not null default '{}';
alter table public.user_state add column if not exists journal jsonb not null default '{}';
alter table public.user_state drop constraint if exists user_state_size_limit;
alter table public.user_state add constraint user_state_size_limit check (
  pg_column_size(stash) < 2000000 and pg_column_size(seen) < 2000000 and pg_column_size(taste) < 500000
  and pg_column_size(review) < 2000000 and pg_column_size(activity) < 500000 and pg_column_size(watch) < 1000000
  and pg_column_size(gami) < 1000000 and pg_column_size(journal) < 500000
) not valid;
alter table public.profiles drop constraint if exists profiles_interests_limit;
alter table public.profiles add constraint profiles_interests_limit check (cardinality(interests) <= 50) not valid;

-- 3. Keep the waitlist from being flooded: at most 2,000 entries.
create or replace function public.enforce_waitlist_cap()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.waitlist) >= 2000 then
    raise exception 'SMARTSCROLLER_WAITLIST_FULL';
  end if;
  new.created_at := now();
  return new;
end; $$;
drop trigger if exists enforce_waitlist_cap on public.waitlist;
create trigger enforce_waitlist_cap before insert on public.waitlist
  for each row execute function public.enforce_waitlist_cap();

-- 4. Joining the waitlist goes through one small function. (Adding rows directly failed whenever the app
--    asked to skip repeats, and it also let anyone test whether an email was already on the list.)
create or replace function public.join_waitlist(addr text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.waitlist (email) values (lower(trim(addr))) on conflict do nothing;
end; $$;
revoke execute on function public.join_waitlist(text) from public;
grant execute on function public.join_waitlist(text) to anon, authenticated;
revoke insert on public.waitlist from anon, authenticated;
drop policy if exists "anyone can join" on public.waitlist;

-- 5. Pin the search path on the small helper (clears a Security Advisor warning).
alter function public.signup_cap() set search_path = '';

notify pgrst, 'reload schema';

-- Check: every table should say true under rls_on, and each should have its rule listed.
select c.relname as table_name, c.relrowsecurity as rls_on,
       coalesce(string_agg(p.polname, ', '), '(no rules: nobody can read it from the app)') as rules
from pg_class c
join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
left join pg_policy p on p.polrelid = c.oid
where c.relkind = 'r'
group by c.relname, c.relrowsecurity
order by 1;
