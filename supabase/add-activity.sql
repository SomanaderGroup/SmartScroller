-- SmartScroller: lets daily goal progress and streaks sync between devices. Safe to run more than once.
alter table public.user_state add column if not exists review jsonb not null default '{}';
alter table public.user_state add column if not exists activity jsonb not null default '{}';
notify pgrst, 'reload schema';
