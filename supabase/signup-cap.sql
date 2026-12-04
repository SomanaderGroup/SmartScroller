-- SmartScroller: cap accounts at 100 and keep a waitlist. Safe to run more than once.
-- To change the cap later, edit the number in signup_cap() and run this again.

create or replace function public.signup_cap() returns int language sql immutable as $$ select 100 $$;

-- 1. Block new accounts once the cap is reached (existing accounts are untouched)
create or replace function public.enforce_signup_cap()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from auth.users) >= public.signup_cap() then
    raise exception 'SMARTSCROLLER_FULL: SmartScroller is full right now';
  end if;
  return new;
end; $$;
drop trigger if exists enforce_signup_cap on auth.users;
create trigger enforce_signup_cap before insert on auth.users
  for each row execute function public.enforce_signup_cap();

-- 2. Let the app show how many spots are left (numbers only, no personal data)
create or replace function public.signup_status()
returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('used', (select count(*) from auth.users), 'cap', public.signup_cap(),
                           'full', (select count(*) from auth.users) >= public.signup_cap());
$$;
grant execute on function public.signup_status() to anon, authenticated;

-- 3. Waitlist: anyone can add their email; nobody can read the list through the app
create table if not exists public.waitlist (
  email text primary key check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and char_length(email) <= 200),
  created_at timestamptz not null default now()
);
alter table public.waitlist enable row level security;
drop policy if exists "anyone can join" on public.waitlist;
create policy "anyone can join" on public.waitlist for insert to anon, authenticated with check (true);
grant insert on public.waitlist to anon, authenticated;

notify pgrst, 'reload schema';

select public.signup_status() as status;
-- To see the waitlist later: Table Editor > waitlist (only you can see it there).
