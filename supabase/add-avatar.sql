-- SmartScroller: lets each member's profile photo sync between their devices. Safe to run more than once.
-- Paste into Supabase > SQL Editor > New query, then press Run. It changes no existing data.
-- The app shrinks the photo on the phone to a 128 x 128 picture (about 10 KB) before it's saved,
-- so it lives in the member's own profile row. No storage bucket is needed.

alter table public.profiles add column if not exists avatar text;

-- only small JPEG or WebP pictures are accepted, nothing else can be stored in this column
alter table public.profiles drop constraint if exists profiles_avatar_check;
alter table public.profiles add constraint profiles_avatar_check check (
  avatar is null or (
    char_length(avatar) <= 20000
    and avatar ~ '^data:image/(jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$'
  )
);

-- the existing "own profile" rule still applies: each member can only see and change their own photo
notify pgrst, 'reload schema';

select column_name from information_schema.columns
where table_schema = 'public' and table_name = 'profiles' and column_name = 'avatar';
