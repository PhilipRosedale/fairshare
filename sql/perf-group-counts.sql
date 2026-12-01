-- Performance, phase 1: group counts and stats computed on the server.
--
-- The app used to count and total things by downloading rows: one row per
-- member to count a group's members, every member's balance to get the total
-- supply, every transaction in the last 30 days for the fee and income totals
-- and each member's received/sent amounts. The API returns at most 1,000 rows
-- per request (max_rows), so in a group bigger than that those numbers were
-- silently wrong, and slow before that.
--
--   groups.member_count        active members, kept current by a trigger on
--                              members (membership changes are rare, so the
--                              extra write is cheap; balances are not
--                              counted this way because every payment would
--                              then queue on the group's row)
--   group_stats(group)         the Statistics card, in one call
--   group_member_flows(group)  received/sent per member over the last N days
--
-- Both functions are for active members of the group, like the tables they
-- read (transactions and members are member-only under RLS).
--
-- Re-running this file is safe, and recounts member_count from scratch.
--
-- Apply: supabase db query --linked -f sql/perf-group-counts.sql
-- Needs sql/perf-indexes.sql first.

begin;

-- ----- member_count -------------------------------------------------

alter table public.groups
  add column if not exists member_count integer not null default 0;

-- Only the trigger below (and this file's recount) may set member_count.
-- A group's creator can update the groups row directly, and anyone can
-- insert one, so a direct write keeps the old value (0 for a new group).
-- pg_trigger_depth() > 1 means the update came from another trigger, i.e.
-- members_sync_member_count().
create or replace function public.groups_protect_member_count()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if pg_trigger_depth() > 1
     or coalesce(current_setting('union.recount_members', true), '') = 'on' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.member_count := 0;
  else
    new.member_count := old.member_count;
  end if;
  return new;
end;
$$;

drop trigger if exists groups_protect_member_count on public.groups;
create trigger groups_protect_member_count
  before insert or update on public.groups
  for each row execute function public.groups_protect_member_count();

-- +1 when a membership becomes active, -1 when it stops being active (left,
-- removed, deleted, or moved to another group). Increments rather than a
-- recount, so two people joining at once can't both write a stale total.
create or replace function public.members_sync_member_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_was boolean := tg_op in ('UPDATE', 'DELETE') and old.status = 'active';
  v_is  boolean := tg_op in ('INSERT', 'UPDATE') and new.status = 'active';
begin
  if tg_op = 'UPDATE' and v_was and v_is and old.group_id = new.group_id then
    return null;
  end if;
  if v_was then
    update public.groups set member_count = greatest(member_count - 1, 0)
     where id = old.group_id;
  end if;
  if v_is then
    update public.groups set member_count = member_count + 1
     where id = new.group_id;
  end if;
  return null;
end;
$$;

revoke all on function public.members_sync_member_count() from public;

drop trigger if exists members_sync_member_count on public.members;
-- Not on balance or last_income_at changes: those happen on every payment.
create trigger members_sync_member_count
  after insert or delete or update of status, group_id on public.members
  for each row execute function public.members_sync_member_count();

-- Recount every group from scratch.
select set_config('union.recount_members', 'on', true);
update public.groups g
   set member_count = coalesce(c.n, 0)
  from (
    select gr.id, (select count(*) from public.members m
                    where m.group_id = gr.id and m.status = 'active')::int as n
    from public.groups gr
  ) c
 where c.id = g.id
   and g.member_count is distinct from coalesce(c.n, 0);
select set_config('union.recount_members', '', true);

-- ----- group_stats ---------------------------------------------------

-- The Statistics card for one group. Null for anyone who isn't an active
-- member. Totals cover active members' balances and all of the group's
-- transactions; the 30-day figures split peer fees from minted daily income
-- (from_user is null), as the card shows them.
create or replace function public.group_stats(p_group_id uuid)
returns json
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_since timestamptz := now() - interval '30 days';
  v_out   json;
begin
  if not public.is_group_member(p_group_id) then
    return null;
  end if;

  select json_build_object(
    'active_members',  (select count(*) from public.members
                         where group_id = p_group_id and status = 'active'),
    'pending_members', (select count(*) from public.members
                         where group_id = p_group_id and status = 'pending'),
    'total_supply',    (select coalesce(sum(balance), 0) from public.members
                         where group_id = p_group_id and status = 'active'),
    'tx_count',        (select count(*) from public.transactions
                         where group_id = p_group_id),
    'fees_30d',        (select coalesce(sum(fee), 0) from public.transactions
                         where group_id = p_group_id and created_at >= v_since
                           and from_user is not null),
    'income_30d',      (select coalesce(sum(amount), 0) from public.transactions
                         where group_id = p_group_id and created_at >= v_since
                           and from_user is null)
  ) into v_out;

  return v_out;
end;
$$;

revoke all on function public.group_stats(uuid) from public;
grant execute on function public.group_stats(uuid) to authenticated;

-- ----- group_member_flows --------------------------------------------

-- What each member received and sent in peer payments over the last p_days
-- (minted daily income is left out: it's the same for everyone). Senders
-- count the full amount, recipients the amount net of the fee, matching the
-- balance changes send_currency makes. Members with no payments are omitted.
create or replace function public.group_member_flows(p_group_id uuid, p_days integer default 30)
returns table (user_id uuid, received numeric, sent numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_group_member(p_group_id) then
    return;
  end if;

  return query
  with recent as (
    select t.from_user, t.to_user, t.amount, t.fee
    from public.transactions t
    where t.group_id = p_group_id
      and t.created_at >= now() - make_interval(days => greatest(coalesce(p_days, 30), 1))
      and t.from_user is not null
  )
  select f.user_id, sum(f.received), sum(f.sent)
  from (
    select r.from_user as user_id, 0::numeric as received, r.amount as sent from recent r
    union all
    select r.to_user, r.amount - coalesce(r.fee, 0), 0::numeric from recent r where r.to_user is not null
  ) f
  group by f.user_id;
end;
$$;

revoke all on function public.group_member_flows(uuid, integer) from public;
grant execute on function public.group_member_flows(uuid, integer) to authenticated;

commit;

-- Tell the API about the new column and functions.
notify pgrst, 'reload schema';
