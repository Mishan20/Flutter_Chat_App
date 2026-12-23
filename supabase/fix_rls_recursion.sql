-- ============================================================================
-- MI Chat - FIX RLS Infinite Recursion on conversation_participants / messages
-- Run this in: Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ============================================================================

-- Safe SECURITY DEFINER helpers (bypass RLS internally to prevent recursion)
create or replace function public.is_conversation_member(p_conversation_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.conversations c
    where c.id = p_conversation_id
      and (c.user1_id = auth.uid() or c.user2_id = auth.uid())
  )
  or exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = p_conversation_id
      and cp.user_id = auth.uid()
  );
$$;

create or replace function public.is_conversation_admin(p_conversation_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = p_conversation_id
      and cp.user_id = auth.uid()
      and cp.role = 'admin'
  );
$$;

-- Fix conversation_participants policies (ZERO self-referencing recursion!)
drop policy if exists "Users can view participants of their conversations" on public.conversation_participants;
create policy "Users can view participants of their conversations"
  on public.conversation_participants for select
  to authenticated
  using (user_id = auth.uid() or public.is_conversation_member(conversation_id));

drop policy if exists "Authenticated users can add participants" on public.conversation_participants;
create policy "Authenticated users can add participants"
  on public.conversation_participants for insert
  to authenticated
  with check (true);

drop policy if exists "Users can leave or admins can remove participants" on public.conversation_participants;
create policy "Users can leave or admins can remove participants"
  on public.conversation_participants for delete
  to authenticated
  using (user_id = auth.uid() or public.is_conversation_admin(conversation_id));

-- Fix conversations policies
drop policy if exists "Users can view their own conversations" on public.conversations;
create policy "Users can view their own conversations"
  on public.conversations for select
  to authenticated
  using (public.is_conversation_member(id));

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
  using (public.is_conversation_member(id));

-- Fix messages policies
drop policy if exists "Users can view messages in their conversations" on public.messages;
create policy "Users can view messages in their conversations"
  on public.messages for select
  to authenticated
  using (public.is_conversation_member(conversation_id));

drop policy if exists "Users can send messages in their conversations" on public.messages;
create policy "Users can send messages in their conversations"
  on public.messages for insert
  to authenticated
  with check (
    sender_id = auth.uid()
    and public.is_conversation_member(conversation_id)
  );

drop policy if exists "Users can mark received messages as seen" on public.messages;
create policy "Users can mark received messages as seen"
  on public.messages for update
  to authenticated
  using (public.is_conversation_member(conversation_id));

drop policy if exists "Users can delete their own messages" on public.messages;
create policy "Users can delete their own messages"
  on public.messages for delete
  to authenticated
  using (sender_id = auth.uid());
