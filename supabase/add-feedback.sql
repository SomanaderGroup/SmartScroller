-- SmartScroller: private feedback from members and visitors. Safe to run more than once.
-- Paste into Supabase > SQL Editor > New query, then press Run. It changes no existing data.
--
-- What it does:
--   * Adds a "feedback" table for the in-app "Send feedback" box and the "What's new" thumbs up or down.
--   * People can only ADD feedback. Nobody can read, change or delete it from the app or the website,
--     not even their own. Only you can read it, in Supabase > Table Editor > feedback.
--   * Signed-in members are linked to their account so you can follow up. Deleting an account deletes
--     that member's feedback too (matches the promise in "Delete my account").
--   * Limits stop anyone flooding the free database.

create table if not exists public.feedback (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  user_id uuid references auth.users (id) on delete cascade,
  kind text not null default 'general',        -- 'general' = Send feedback box, 'release' = What's new note
  topic text,                                  -- idea, problem or other (Send feedback box only)
  release text,                                -- which SmartScroller release it's about, e.g. '18 Dec 2026'
  rating smallint,                             -- 1 = thumbs up, -1 = thumbs down
  message text,
  contact text,                                -- optional reply email, only asked when not signed in
  source text not null default 'app',          -- 'app' or 'web' (the marketing page form, later)
  constraint feedback_kind_check check (kind in ('general', 'release')),
  constraint feedback_topic_check check (topic is null or topic in ('idea', 'problem', 'other')),
  constraint feedback_release_check check (release is null or char_length(release) <= 40),
  constraint feedback_rating_check check (rating is null or rating in (-1, 1)),
  constraint feedback_message_check check (message is null or char_length(message) <= 2000),
  constraint feedback_contact_check check (contact is null or (char_length(contact) <= 200 and contact ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  constraint feedback_source_check check (source in ('app', 'web')),
  constraint feedback_not_empty check (rating is not null or char_length(trim(coalesce(message, ''))) > 0)
);
create index if not exists feedback_created_at_idx on public.feedback (created_at desc);
create index if not exists feedback_user_idx on public.feedback (user_id, created_at desc);
alter table public.feedback enable row level security;

-- Each new note: stamp who sent it and when (people can't fake either), then apply the limits.
create or replace function public.feedback_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  new.id := gen_random_uuid();
  new.created_at := now();
  new.user_id := uid;
  new.message := nullif(trim(new.message), '');
  if uid is not null then new.contact := null; end if;   -- members are reached through their account email
  if (select count(*) from public.feedback) >= 20000 then
    raise exception 'SMARTSCROLLER_FEEDBACK_FULL';
  end if;
  if uid is not null then
    if (select count(*) from public.feedback where user_id = uid and created_at > now() - interval '1 hour') >= 10
       or (select count(*) from public.feedback where user_id = uid and created_at > now() - interval '1 day') >= 30 then
      raise exception 'SMARTSCROLLER_FEEDBACK_LIMIT';
    end if;
  else
    -- visitors who aren't signed in share one small allowance
    if (select count(*) from public.feedback where user_id is null and created_at > now() - interval '1 hour') >= 20
       or (select count(*) from public.feedback where user_id is null and created_at > now() - interval '1 day') >= 100 then
      raise exception 'SMARTSCROLLER_FEEDBACK_LIMIT';
    end if;
  end if;
  return new;
end; $$;
-- the guard only runs as part of adding a note; nobody can call it directly
revoke execute on function public.feedback_guard() from public, anon, authenticated;
drop trigger if exists feedback_guard on public.feedback;
create trigger feedback_guard before insert on public.feedback
  for each row execute function public.feedback_guard();

-- Add only: no reading, changing or deleting from the app or website.
revoke all on public.feedback from anon, authenticated;
grant insert (kind, topic, release, rating, message, contact, source) on public.feedback to anon, authenticated;
drop policy if exists "add feedback" on public.feedback;
create policy "add feedback" on public.feedback
  for insert to anon, authenticated
  with check (user_id is not distinct from (select auth.uid()));

notify pgrst, 'reload schema';

-- Check: should show rls_on = true and the one rule "add feedback".
select c.relname as table_name, c.relrowsecurity as rls_on, string_agg(p.polname, ', ') as rules
from pg_class c
join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
left join pg_policy p on p.polrelid = c.oid
where c.relname = 'feedback'
group by c.relname, c.relrowsecurity;
