-- SmartScroller: lets Sparks, badges and the private wins journal sync between devices. Safe to run more than once.
-- Paste into Supabase > SQL Editor > New query, then press Run. It changes no existing data.
alter table public.user_state add column if not exists review jsonb not null default '{}';
alter table public.user_state add column if not exists activity jsonb not null default '{}';
alter table public.user_state add column if not exists watch jsonb not null default '{}';
alter table public.user_state add column if not exists gami jsonb not null default '{}';
alter table public.user_state add column if not exists journal jsonb not null default '{}';

-- size limits so one account can't fill the free database (far above normal use)
alter table public.user_state drop constraint if exists user_state_size_limit;
alter table public.user_state add constraint user_state_size_limit check (
  pg_column_size(stash) < 2000000 and pg_column_size(seen) < 2000000 and pg_column_size(taste) < 500000
  and pg_column_size(review) < 2000000 and pg_column_size(activity) < 500000 and pg_column_size(watch) < 1000000
  and pg_column_size(gami) < 1000000 and pg_column_size(journal) < 500000
) not valid;

-- the journal is private: the existing "own state" rule means each member can only read and write their own row
notify pgrst, 'reload schema';

select column_name from information_schema.columns
where table_schema = 'public' and table_name = 'user_state' and column_name in ('gami', 'journal');
