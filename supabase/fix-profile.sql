-- SmartScroller: safe to run more than once. Creates anything missing and fixes access.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text check (char_length(display_name) <= 60),
  interests text[] not null default '{}',
  daily_goal int not null default 10 check (daily_goal between 1 and 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.user_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  stash jsonb not null default '{"lists":[{"id":"keep","name":"Keep"}],"items":[]}',
  seen jsonb not null default '[]',
  taste jsonb not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
alter table public.user_state enable row level security;
drop policy if exists "own profile" on public.profiles;
create policy "own profile" on public.profiles for all to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
drop policy if exists "own state" on public.user_state;
create policy "own state" on public.user_state for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- let signed-in users reach the tables through the app (row rules above still apply)
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles, public.user_state to authenticated;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name) values (new.id, split_part(new.email, '@', 1)) on conflict do nothing;
  insert into public.user_state (user_id) values (new.id) on conflict do nothing;
  return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- add rows for anyone who signed up before this ran
insert into public.profiles (id, display_name) select id, split_part(email, '@', 1) from auth.users on conflict do nothing;
insert into public.user_state (user_id) select id from auth.users on conflict do nothing;

-- refresh the app's view of the tables
notify pgrst, 'reload schema';

select (select count(*) from public.profiles) as profiles, (select count(*) from public.user_state) as user_state;
