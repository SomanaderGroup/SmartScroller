-- SmartScroller: lets quiz progress (Review tab) sync between devices. Safe to run more than once.
alter table public.user_state add column if not exists review jsonb not null default '{}';
notify pgrst, 'reload schema';
