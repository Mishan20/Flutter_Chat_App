-- ============================================================================
-- MI Chat - Supabase Database & Storage Schema
-- Run this entire script once in: Supabase Dashboard -> SQL Editor -> New Query
-- ============================================================================

-- 1. PROFILES TABLE (extends auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text,
  name text not null default 'User',
  avatar_url text not null default '',
  bio text not null default 'Hey there! I am using MI Chat.',
  is_online boolean not null default false,
  last_seen timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "Profiles are viewable by authenticated users" on public.profiles;
create policy "Profiles are viewable by authenticated users"
  on public.profiles for select
  to authenticated
  using (true);

drop policy if exists "Users can insert their own profile" on public.profiles;
create policy "Users can insert their own profile"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id);

drop policy if exists "Users can update their own profile" on public.profiles;
create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Auto-create profile when a new user signs up
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email, name, avatar_url)
  values (
    new.id,
    new.email,
    coalesce(
      new.raw_user_meta_data ->> 'name',
      new.raw_user_meta_data ->> 'full_name',
      split_part(new.email, '@', 1),
      'User'
    ),
    coalesce(new.raw_user_meta_data ->> 'avatar_url', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 2. CONVERSATIONS TABLE (1-to-1 chats with canonical ordering user1_id < user2_id)
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  user1_id uuid not null references public.profiles (id) on delete cascade,
  user2_id uuid not null references public.profiles (id) on delete cascade,
  last_message text not null default '',
  last_message_type text not null default 'text', -- 'text' | 'image'
  last_message_sender_id uuid references public.profiles (id) on delete set null,
  last_message_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint unique_conversation_pair unique (user1_id, user2_id),
  constraint ordered_users check (user1_id < user2_id)
);

create index if not exists idx_conversations_user1 on public.conversations (user1_id);
create index if not exists idx_conversations_user2 on public.conversations (user2_id);
create index if not exists idx_conversations_last_msg on public.conversations (last_message_at desc);

alter table public.conversations enable row level security;

drop policy if exists "Users can view their own conversations" on public.conversations;
create policy "Users can view their own conversations"
  on public.conversations for select
  to authenticated
  using (auth.uid() = user1_id or auth.uid() = user2_id);

drop policy if exists "Users can create conversations they belong to" on public.conversations;
create policy "Users can create conversations they belong to"
  on public.conversations for insert
  to authenticated
  with check (auth.uid() = user1_id or auth.uid() = user2_id);

drop policy if exists "Users can update their own conversations" on public.conversations;
create policy "Users can update their own conversations"
  on public.conversations for update
  to authenticated
  using (auth.uid() = user1_id or auth.uid() = user2_id);

-- Helper RPC to safely get or create a 1-to-1 conversation
create or replace function public.get_or_create_conversation(other_user_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  me uuid := auth.uid();
  u1 uuid;
  u2 uuid;
  conv_id uuid;
begin
  if me is null then
    raise exception 'Not authenticated';
  end if;
  if me = other_user_id then
    raise exception 'Cannot create conversation with yourself';
  end if;

  if me < other_user_id then
    u1 := me;
    u2 := other_user_id;
  else
    u1 := other_user_id;
    u2 := me;
  end if;

  select id into conv_id
  from public.conversations
  where user1_id = u1 and user2_id = u2;

  if conv_id is null then
    insert into public.conversations (user1_id, user2_id)
    values (u1, u2)
    on conflict (user1_id, user2_id) do nothing
    returning id into conv_id;

    if conv_id is null then
      select id into conv_id
      from public.conversations
      where user1_id = u1 and user2_id = u2;
    end if;
  end if;

  return conv_id;
end;
$$;

-- 3. MESSAGES TABLE
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  sender_id uuid not null references public.profiles (id) on delete cascade,
  content text not null default '',
  message_type text not null default 'text', -- 'text' | 'image'
  image_url text,
  reply_to_id uuid references public.messages (id) on delete set null,
  is_seen boolean not null default false,
  seen_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_messages_conversation on public.messages (conversation_id, created_at desc);
create index if not exists idx_messages_unread on public.messages (conversation_id, sender_id, is_seen);

alter table public.messages enable row level security;

drop policy if exists "Users can view messages in their conversations" on public.messages;
create policy "Users can view messages in their conversations"
  on public.messages for select
  to authenticated
  using (
    exists (
      select 1 from public.conversations c
      where c.id = conversation_id
        and (c.user1_id = auth.uid() or c.user2_id = auth.uid())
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
        and (c.user1_id = auth.uid() or c.user2_id = auth.uid())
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
        and (c.user1_id = auth.uid() or c.user2_id = auth.uid())
    )
  );

drop policy if exists "Users can delete their own messages" on public.messages;
create policy "Users can delete their own messages"
  on public.messages for delete
  to authenticated
  using (sender_id = auth.uid());

-- Auto-update conversation summary when a message is inserted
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
      else new.content
    end,
    last_message_type = new.message_type,
    last_message_sender_id = new.sender_id,
    last_message_at = new.created_at
  where id = new.conversation_id;
  return new;
end;
$$;

drop trigger if exists on_message_inserted on public.messages;
create trigger on_message_inserted
  after insert on public.messages
  for each row execute procedure public.update_conversation_on_message();

-- 4. ENABLE REALTIME
alter publication supabase_realtime add table public.profiles;
alter publication supabase_realtime add table public.conversations;
alter publication supabase_realtime add table public.messages;

-- 5. STORAGE BUCKET FOR AVATARS & CHAT IMAGES
insert into storage.buckets (id, name, public)
values ('chat-media', 'chat-media', true)
on conflict (id) do nothing;

drop policy if exists "Chat media is publicly readable" on storage.objects;
create policy "Chat media is publicly readable"
  on storage.objects for select
  using (bucket_id = 'chat-media');

drop policy if exists "Authenticated users can upload chat media" on storage.objects;
create policy "Authenticated users can upload chat media"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'chat-media');

drop policy if exists "Users can update their own chat media" on storage.objects;
create policy "Users can update their own chat media"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'chat-media' and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "Users can delete their own chat media" on storage.objects;
create policy "Users can delete their own chat media"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'chat-media' and auth.uid()::text = (storage.foldername(name))[1]);
