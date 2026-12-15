-- SmartScroller: fairer sign-up cap and "Delete my account". Safe to run more than once.
-- Paste into Supabase > SQL Editor > New query, then press Run. It changes no existing data.

-- 1. Only confirmed members use one of the spots. Sign-ups that never confirm their email no longer
--    block real people. The check runs when an account is created and again when its email is confirmed,
--    so the cap still can't be passed.
create or replace function public.enforce_signup_cap()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from auth.users where email_confirmed_at is not null) >= public.signup_cap() then
    raise exception 'SMARTSCROLLER_FULL: SmartScroller is full right now';
  end if;
  return new;
end; $$;
drop trigger if exists enforce_signup_cap on auth.users;
create trigger enforce_signup_cap before insert on auth.users
  for each row execute function public.enforce_signup_cap();
drop trigger if exists enforce_signup_cap_confirm on auth.users;
create trigger enforce_signup_cap_confirm before update of email_confirmed_at on auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.enforce_signup_cap();

-- the "spots left" number counts confirmed members too
create or replace function public.signup_status()
returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'used', (select count(*) from auth.users where email_confirmed_at is not null),
    'cap', public.signup_cap(),
    'full', (select count(*) from auth.users where email_confirmed_at is not null) >= public.signup_cap());
$$;
grant execute on function public.signup_status() to anon, authenticated;

-- 2. Members can delete their own account from the app. Their profile and synced progress go with it.
--    Nobody can delete anyone else's account: the function only ever deletes the signed-in member.
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;
  delete from auth.users where id = auth.uid();
end; $$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

notify pgrst, 'reload schema';

-- Check: shows confirmed members, all sign-ups, and the cap.
select (select count(*) from auth.users where email_confirmed_at is not null) as confirmed_members,
       (select count(*) from auth.users) as all_sign_ups,
       public.signup_cap() as cap;
