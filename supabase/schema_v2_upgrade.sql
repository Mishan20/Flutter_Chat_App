-- ============================================================================
-- MI Chat v2 Upgrade - WhatsApp Features Migration
-- Safe to run on top of schema.sql (idempotent).
-- Run in: Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ============================================================================

-- 1. PRIVACY & PHONE OPTIONS ON PROFILES
alter table public.profiles
  add column if not exists phone text,
  add column if not exists show_last_seen boolean not null default true,
  add column if not exists show_online_status boolean not null default true,
  add column if not exists show_read_receipts boolean not null default true;

create unique index if not exists idx_profiles_phone on public.profiles (phone) where phone is not null and phone <> '';

-- 2. GROUP CHAT SUPPORT ON CONVERSATIONS
alter table public.conversations
  add column if not exists is_group boolean not null default false,
  add column if not exists group_name text,
  add column if not exists group_avatar_url text not null default '',
  add column if not exists group_description text not null default '',
  add column if not exists created_by uuid references public.profiles (id) on delete set null;

-- Allow group rows where user1_id / user2_id can be null
alter table public.conversations alter column user1_id drop not null;
alter table public.conversations alter column user2_id drop not null;

-- Replace strict ordered_users check so groups are allowed
alter table public.conversations drop constraint if exists ordered_users;
alter table public.conversations add constraint ordered_direct_users
  check (is_group = true or (user1_id is not null and user2_id is not null and user1_id < user2_id));

-- Participants table for group chats
create table if not exists public.conversation_participants (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'member', -- 'admin' | 'member'
  joined_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create index if not exists idx_participants_user on public.conversation_participants (user_id);

alter table public.conversation_participants enable row level security;

drop policy if exists "Users can view participants of their conversations" on public.conversation_participants;
create policy "Users can view participants of their conversations"
  on public.conversation_participants for select
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = conversation_id
        and cp.user_id = auth.uid()
    )
  );

drop policy if exists "Authenticated users can add participants" on public.conversation_participants;
create policy "Authenticated users can add participants"
  on public.conversation_participants for insert
  to authenticated
  with check (true);

drop policy if exists "Users can leave or admins can remove participants" on public.conversation_participants;
create policy "Users can leave or admins can remove participants"
  on public.conversation_participants for delete
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = conversation_id
        and cp.user_id = auth.uid()
        and cp.role = 'admin'
    )
  );

-- Update conversations RLS to include group membership
drop policy if exists "Users can view their own conversations" on public.conversations;
create policy "Users can view their own conversations"
  on public.conversations for select
  to authenticated
  using (
    auth.uid() = user1_id
    or auth.uid() = user2_id
    or exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = id and cp.user_id = auth.uid()
    )
  );

drop policy if exists "Users can create conversations they belong to" on public.conversations;
create policy "Users can create conversations they belong to"
  on public.conversations for insert
  to authenticated
  with check (
    auth.uid() = user1_id
    or auth.uid() = user2_id
    or (is_group = true and created_by = auth.uid())
  );

drop policy if exists "Users can update their own conversations" on public.conversations;
create policy "Users can update their own conversations"
  on public.conversations for update
  to authenticated
  using (
    auth.uid() = user1_id
    or auth.uid() = user2_id
    or exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = id and cp.user_id = auth.uid()
    )
  );

-- RPC to create a group chat atomically
create or replace function public.create_group_conversation(
  p_name text,
  p_description text default '',
  p_avatar_url text default '',
  p_member_ids uuid[] default '{}'
)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  me uuid := auth.uid();
  conv_id uuid;
  mid uuid;
begin
  if me is null then
    raise exception 'Not authenticated';
  end if;

  insert into public.conversations (
    is_group, group_name, group_description, group_avatar_url, created_by, last_message
  )
  values (
    true, trim(p_name), coalesce(trim(p_description), ''), coalesce(p_avatar_url, ''), me, 'Group created'
  )
  returning id into conv_id;

  insert into public.conversation_participants (conversation_id, user_id, role)
  values (conv_id, me, 'admin')
  on conflict do nothing;

  foreach mid in array p_member_ids loop
    if mid is not null and mid <> me then
      insert into public.conversation_participants (conversation_id, user_id, role)
      values (conv_id, mid, 'member')
      on conflict do nothing;
    end if;
  end loop;

  return conv_id;
end;
$$;

-- 3. VOICE NOTES, REPLIES & REACTIONS ON MESSAGES
alter table public.messages
  add column if not exists audio_url text,
  add column if not exists audio_duration_sec int,
  add column if not exists reactions jsonb not null default '{}'::jsonb;

-- Update messages RLS to include group membership
drop policy if exists "Users can view messages in their conversations" on public.messages;
create policy "Users can view messages in their conversations"
  on public.messages for select
  to authenticated
  using (
    exists (
      select 1 from public.conversations c
      where c.id = conversation_id
        and (
          c.user1_id = auth.uid()
          or c.user2_id = auth.uid()
          or exists (
            select 1 from public.conversation_participants cp
            where cp.conversation_id = c.id and cp.user_id = auth.uid()
          )
        )
    )
  );

drop policy if exists "Users can send messages in their conversations" on public.messages;
create policy "Users can send messages in their conversations"
  on public.messages for insert
  to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.conversations c
      where c.id = conversation_id
        and (
          c.user1_id = auth.uid()
          or c.user2_id = auth.uid()
          or exists (
            select 1 from public.conversation_participants cp
            where cp.conversation_id = c.id and cp.user_id = auth.uid()
          )
        )
    )
  );

drop policy if exists "Users can mark received messages as seen" on public.messages;
create policy "Users can mark received messages as seen"
  on public.messages for update
  to authenticated
  using (
    exists (
      select 1 from public.conversations c
      where c.id = conversation_id
        and (
          c.user1_id = auth.uid()
          or c.user2_id = auth.uid()
          or exists (
            select 1 from public.conversation_participants cp
            where cp.conversation_id = c.id and cp.user_id = auth.uid()
          )
        )
    )
  );

-- Update trigger for voice message preview
create or replace function public.update_conversation_on_message()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  update public.conversations
  set
    last_message = case
      when new.message_type = 'image' then
        case when coalesce(trim(new.content), '') <> '' then new.content else 'Photo' end
      when new.message_type = 'audio' then 'Voice message'
      else new.content
    end,
    last_message_type = new.message_type,
    last_message_sender_id = new.sender_id,
    last_message_at = new.created_at
  where id = new.conversation_id;
  return new;
end;
$$;

-- 4. STATUS / STORIES TABLE (24-hour WhatsApp-style updates)
create table if not exists public.statuses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  media_type text not null default 'text', -- 'text' | 'image'
  text_content text not null default '',
  image_url text,
  bg_color text not null default '#075E54',
  viewer_ids uuid[] not null default '{}',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours')
);

create index if not exists idx_statuses_expires on public.statuses (expires_at desc);

alter table public.statuses enable row level security;

drop policy if exists "Authenticated users can view active statuses" on public.statuses;
create policy "Authenticated users can view active statuses"
  on public.statuses for select
  to authenticated
  using (expires_at > now());

drop policy if exists "Users can create their own statuses" on public.statuses;
create policy "Users can create their own statuses"
  on public.statuses for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update status viewers" on public.statuses;
create policy "Users can update status viewers"
  on public.statuses for update
  to authenticated
  using (expires_at > now());

drop policy if exists "Users can delete their own statuses" on public.statuses;
create policy "Users can delete their own statuses"
  on public.statuses for delete
  to authenticated
  using (auth.uid() = user_id);

-- 5. ENABLE REALTIME FOR NEW TABLES (safe ignore if already added)
do $$
begin
  alter publication supabase_realtime add table public.statuses;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.conversation_participants;
exception when duplicate_object then null;
end $$;
