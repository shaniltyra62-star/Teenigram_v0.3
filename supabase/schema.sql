-- TEENIGRAM DATABASE SETUP
-- Supabase dashboard -> SQL Editor -> New query -> paste ALL of this -> Run.
-- Safe to run more than once. Every object is prefixed tg_ so it never touches other tables in your project.

-- ---------- tables ----------
create table if not exists tg_profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique,
  display_name text,
  avatar_url text,
  bio text,
  created_at timestamptz default now()
);

create table if not exists tg_conversations (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('direct','group','channel')),
  title text,
  description text,
  created_by uuid references tg_profiles(id),
  created_at timestamptz default now()
);
alter table tg_conversations add column if not exists description text;

create table if not exists tg_members (
  conversation_id uuid references tg_conversations on delete cascade,
  user_id uuid references tg_profiles on delete cascade,
  role text not null default 'member',
  last_read_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
alter table tg_members add column if not exists last_read_at timestamptz not null default now();

create table if not exists tg_messages (
  id bigint generated always as identity primary key,
  conversation_id uuid not null references tg_conversations on delete cascade,
  sender_id uuid not null references tg_profiles default auth.uid(),
  body text,
  image_url text,
  reply_to bigint references tg_messages,
  edited_at timestamptz,
  deleted boolean not null default false,
  created_at timestamptz default now()
);
alter table tg_messages add column if not exists image_url text;
alter table tg_messages add column if not exists edited_at timestamptz;
alter table tg_messages add column if not exists deleted boolean not null default false;
create index if not exists tg_messages_conv_idx on tg_messages (conversation_id, created_at);

create table if not exists tg_reactions (
  message_id bigint not null references tg_messages on delete cascade,
  conversation_id uuid not null references tg_conversations on delete cascade,
  user_id uuid not null default auth.uid() references tg_profiles on delete cascade,
  emoji text not null,
  primary key (message_id, user_id, emoji)
);
alter table tg_reactions replica identity full;

-- ---------- helper checks ----------
create or replace function tg_is_member(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tg_members where conversation_id = cid and user_id = auth.uid())
$$;

-- In channels only owners/admins can post; in chats and groups every member can.
create or replace function tg_can_post(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from tg_members m join tg_conversations c on c.id = m.conversation_id
    where m.conversation_id = cid and m.user_id = auth.uid()
      and (c.kind <> 'channel' or m.role in ('owner','admin')))
$$;

-- ---------- security rules ----------
alter table tg_profiles enable row level security;
alter table tg_conversations enable row level security;
alter table tg_members enable row level security;
alter table tg_messages enable row level security;
alter table tg_reactions enable row level security;

drop policy if exists "tg_profiles readable" on tg_profiles;
create policy "tg_profiles readable" on tg_profiles for select to authenticated using (true);
drop policy if exists "own profile update" on tg_profiles;
create policy "own profile update" on tg_profiles for update to authenticated using (id = auth.uid());

drop policy if exists "tg_members see chats" on tg_conversations;
create policy "tg_members see chats" on tg_conversations for select to authenticated
  using (tg_is_member(id) or kind = 'channel');

drop policy if exists "tg_members see tg_members" on tg_members;
create policy "tg_members see tg_members" on tg_members for select to authenticated
  using (tg_is_member(conversation_id));

drop policy if exists "tg_members read tg_messages" on tg_messages;
create policy "tg_members read tg_messages" on tg_messages for select to authenticated
  using (tg_is_member(conversation_id));
drop policy if exists "tg_members send tg_messages" on tg_messages;
create policy "tg_members send tg_messages" on tg_messages for insert to authenticated
  with check (sender_id = auth.uid() and tg_can_post(conversation_id));
drop policy if exists "edit own tg_messages" on tg_messages;
create policy "edit own tg_messages" on tg_messages for update to authenticated
  using (sender_id = auth.uid()) with check (sender_id = auth.uid());

drop policy if exists "tg_members see tg_reactions" on tg_reactions;
create policy "tg_members see tg_reactions" on tg_reactions for select to authenticated
  using (tg_is_member(conversation_id));
drop policy if exists "tg_members react" on tg_reactions;
create policy "tg_members react" on tg_reactions for insert to authenticated
  with check (user_id = auth.uid() and tg_is_member(conversation_id)
    and exists (select 1 from tg_messages m where m.id = message_id and m.conversation_id = tg_reactions.conversation_id));
drop policy if exists "remove own reaction" on tg_reactions;
create policy "remove own reaction" on tg_reactions for delete to authenticated
  using (user_id = auth.uid());

-- ---------- profile auto-created at signup (email or Google) ----------
create or replace function tg_handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into tg_profiles (id, username, display_name, avatar_url)
  values (
    new.id,
    'user_' || substr(replace(new.id::text, '-', ''), 1, 8),
    coalesce(nullif(new.raw_user_meta_data->>'display_name', ''),
             new.raw_user_meta_data->>'full_name',
             split_part(new.email, '@', 1)),
    new.raw_user_meta_data->>'avatar_url')
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists tg_on_auth_user_created on auth.users;
create trigger tg_on_auth_user_created after insert on auth.users
  for each row execute function tg_handle_new_user();

-- ---------- chat actions ----------
create or replace function tg_create_direct(other uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select c.id into cid from tg_conversations c
   where c.kind = 'direct'
     and exists (select 1 from tg_members where conversation_id = c.id and user_id = auth.uid())
     and exists (select 1 from tg_members where conversation_id = c.id and user_id = other)
   limit 1;
  if cid is null then
    insert into tg_conversations (kind, created_by) values ('direct', auth.uid()) returning id into cid;
    insert into tg_members (conversation_id, user_id, role)
      values (cid, auth.uid(), 'owner'), (cid, other, 'member')
      on conflict do nothing;
  end if;
  return cid;
end $$;

create or replace function tg_create_group(title text, member_ids uuid[]) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into tg_conversations (kind, title, created_by) values ('group', title, auth.uid()) returning id into cid;
  insert into tg_members (conversation_id, user_id, role) values (cid, auth.uid(), 'owner');
  insert into tg_members (conversation_id, user_id)
    select distinct cid, u from unnest(member_ids) as u where u <> auth.uid();
  return cid;
end $$;

create or replace function tg_create_channel(title text, description text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into tg_conversations (kind, title, description, created_by)
    values ('channel', title, description, auth.uid()) returning id into cid;
  insert into tg_members (conversation_id, user_id, role) values (cid, auth.uid(), 'owner');
  return cid;
end $$;

create or replace function tg_join_channel(cid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if not exists (select 1 from tg_conversations where id = cid and kind = 'channel') then
    raise exception 'not a channel';
  end if;
  insert into tg_members (conversation_id, user_id) values (cid, auth.uid()) on conflict do nothing;
end $$;

create or replace function tg_leave_chat(cid uuid) returns void
language sql security definer set search_path = public as $$
  delete from tg_members where conversation_id = cid and user_id = auth.uid()
$$;

create or replace function tg_mark_read(cid uuid) returns void
language sql security definer set search_path = public as $$
  update tg_members set last_read_at = now() where conversation_id = cid and user_id = auth.uid()
$$;

drop function if exists tg_my_chats();
create or replace function tg_my_chats()
returns table (id uuid, kind text, title text, avatar_url text, last_body text,
               last_at timestamptz, unread bigint)
language sql stable security definer set search_path = public as $$
  select * from (
    select c.id, c.kind,
      case when c.kind = 'direct' then coalesce(p.display_name, p.username) else c.title end as title,
      case when c.kind = 'direct' then p.avatar_url end as avatar_url,
      case when lm.id is null then null
           when lm.deleted then 'Message deleted'
           when lm.image_url is not null and coalesce(lm.body,'') = '' then 'Photo'
           else lm.body end as last_body,
      coalesce(lm.created_at, c.created_at) as last_at,
      (select count(*) from tg_messages m
        where m.conversation_id = c.id and m.created_at > me.last_read_at
          and m.sender_id <> auth.uid() and not m.deleted) as unread
    from tg_conversations c
    join tg_members me on me.conversation_id = c.id and me.user_id = auth.uid()
    left join tg_members o on c.kind = 'direct' and o.conversation_id = c.id and o.user_id <> auth.uid()
    left join tg_profiles p on p.id = o.user_id
    left join lateral (
      select m.id, m.body, m.image_url, m.deleted, m.created_at from tg_messages m
      where m.conversation_id = c.id order by m.created_at desc limit 1) lm on true
  ) t order by last_at desc
$$;

-- ---------- file storage (profile pictures + photos in chats) ----------
insert into storage.buckets (id, name, public)
  values ('tg-avatars', 'tg-avatars', true), ('tg-media', 'tg-media', true)
  on conflict (id) do nothing;

drop policy if exists "teenigram upload own files" on storage.objects;
create policy "teenigram upload own files" on storage.objects for insert to authenticated
  with check (bucket_id in ('tg-avatars','tg-media') and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "teenigram update own files" on storage.objects;
create policy "teenigram update own files" on storage.objects for update to authenticated
  using (bucket_id in ('tg-avatars','tg-media') and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "teenigram read files" on storage.objects;
create policy "teenigram read files" on storage.objects for select
  using (bucket_id in ('tg-avatars','tg-media'));

-- ---------- realtime ----------
do $$
declare t text;
begin
  foreach t in array array['tg_messages','tg_reactions','tg_members'] loop
    begin
      execute format('alter publication supabase_realtime add table %I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- ---------- profiles for accounts that already existed before this setup ----------
insert into tg_profiles (id, username, display_name, avatar_url)
select u.id,
       'user_' || substr(replace(u.id::text, '-', ''), 1, 8),
       coalesce(nullif(u.raw_user_meta_data->>'display_name', ''),
                u.raw_user_meta_data->>'full_name',
                split_part(u.email, '@', 1)),
       u.raw_user_meta_data->>'avatar_url'
from auth.users u
on conflict (id) do nothing;
