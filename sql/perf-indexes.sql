-- Performance, phase 1: indexes.
--
-- Until now most tables had only their primary key, so anything that looked
-- rows up by user or by group read the whole table: "my groups", a group's
-- transactions and activity, direct-message threads, vouches, inbound
-- location shares. That is invisible with a few hundred rows and very slow
-- with millions. This adds the indexes those lookups need.
--
-- Section A serves the app's own queries, access rules (RLS) and RPCs.
-- Section B indexes the remaining foreign keys, so deleting an account or a
-- group (which cascades into, or checks, these tables) doesn't scan them.
--
-- Safe to re-run (IF NOT EXISTS). Plain CREATE INDEX locks writes to a table
-- while it builds; at today's sizes that is milliseconds. On a large table,
-- build one at a time with CREATE INDEX CONCURRENTLY outside a transaction.
--
-- Apply: supabase db query --linked -f sql/perf-indexes.sql

-- ===== A. Lookups the app makes =============================================

-- Groups -------------------------------------------------------------------

-- "My groups" (loadMyGroups, loadOfferGroups), the membership set the access
-- rules use (my_active_group_ids), and "groups we share" (profiles RLS).
create index if not exists members_user_status_idx
  on public.members (user_id, status);

-- A group's active members, oldest first (members list, counts, chat names).
create index if not exists members_group_active_joined_idx
  on public.members (group_id, joined_at)
  where status = 'active';

-- Recent transactions and 30-day totals for a group.
create index if not exists transactions_group_created_idx
  on public.transactions (group_id, created_at desc);

-- The group activity log.
create index if not exists group_events_group_created_idx
  on public.group_events (group_id, created_at desc);

-- Open and resolved amendments for a group.
create index if not exists amendments_group_status_created_idx
  on public.amendments (group_id, status, created_at desc);

-- Claimed sponsorships for a group (members list: "sponsored by").
create index if not exists sponsorships_group_status_idx
  on public.sponsorships (group_id, status);

-- Pending invitations for me, and the ones I sent.
create index if not exists group_invitations_candidate_status_idx
  on public.group_invitations (candidate_id, status, created_at desc);
create index if not exists group_invitations_sponsor_idx
  on public.group_invitations (sponsor_id);

-- Contacts and people ------------------------------------------------------

-- Who has me as a contact: offerings visibility, mutual contacts, trust score.
create index if not exists contacts_contact_user_idx
  on public.contacts (contact_id, user_id);

-- What others have shared with me (contacts list).
create index if not exists contact_shared_contact_user_idx
  on public.contact_shared (contact_id, user_id);

-- Shares sent to me / by me.
create index if not exists contact_shares_to_user_idx
  on public.contact_shares (to_user_id);
create index if not exists contact_shares_from_user_idx
  on public.contact_shares (from_user_id);

-- My notifications by type, newest first (suggested pictures etc.).
create index if not exists contact_notifications_to_type_created_idx
  on public.contact_notifications (to_user_id, notification_type, created_at desc);
create index if not exists contact_notifications_from_user_idx
  on public.contact_notifications (from_user_id);

-- Selfie strips: mine, and the ones taken with a contact.
create index if not exists contact_selfies_user_captured_idx
  on public.contact_selfies (user_id, captured_at desc);
create index if not exists contact_selfies_contact_captured_idx
  on public.contact_selfies (contact_id, captured_at desc);

-- Vouches given and received (trust score, shared attesters, contact history).
create index if not exists attestations_from_to_idx
  on public.attestations (from_user_id, to_user_id);
create index if not exists attestations_to_from_idx
  on public.attestations (to_user_id, from_user_id);

-- Family tree: who someone sponsored.
create index if not exists profiles_sponsor_idx
  on public.profiles (sponsor_id);

-- Location -----------------------------------------------------------------

-- Who is sharing their location with me (Map, Feed, user_locations RLS).
create index if not exists location_shares_to_from_idx
  on public.location_shares (to_user_id, from_user_id);

-- Direct messages ----------------------------------------------------------

-- Conversations I'm in, newest first (dm_other_threads, unread counts).
create index if not exists direct_messages_from_created_idx
  on public.direct_messages (from_user_id, created_at desc);
create index if not exists direct_messages_to_created_idx
  on public.direct_messages (to_user_id, created_at desc);

-- Offerings ----------------------------------------------------------------

-- A poster's open offerings (visibility by contact, "my offerings").
create index if not exists offerings_user_open_idx
  on public.offerings (user_id, created_at desc)
  where closed_at is null;

-- ===== B. Remaining foreign keys ===========================================
-- Deleting a profile or group checks or cascades into each of these.

create index if not exists groups_created_by_idx               on public.groups (created_by);
create index if not exists endorsements_candidate_idx          on public.endorsements (candidate_id);
create index if not exists endorsements_endorser_idx           on public.endorsements (endorser_id);
create index if not exists transactions_from_user_idx          on public.transactions (from_user);
create index if not exists transactions_to_user_idx            on public.transactions (to_user);
create index if not exists votes_user_idx                      on public.votes (user_id);
create index if not exists sponsorships_candidate_idx          on public.sponsorships (candidate_id);
create index if not exists sponsorships_sponsor_idx            on public.sponsorships (sponsor_id);
create index if not exists amendments_proposed_by_idx          on public.amendments (proposed_by);
create index if not exists amendment_votes_user_idx            on public.amendment_votes (user_id);
create index if not exists group_events_actor_idx              on public.group_events (actor_id);
create index if not exists chat_messages_user_idx              on public.chat_messages (user_id);
create index if not exists group_documents_updated_by_idx      on public.group_documents (updated_by);
create index if not exists document_history_user_idx           on public.document_history (user_id);
create index if not exists meet_requests_user_idx              on public.meet_requests (user_id);
create index if not exists meet_requests_group_idx             on public.meet_requests (group_id);
create index if not exists meet_requests_used_by_idx           on public.meet_requests (used_by);
create index if not exists contacts_introduced_by_idx          on public.contacts (introduced_by_user_id);
create index if not exists contact_intros_contact_a_idx        on public.contact_intros (contact_a_id);
create index if not exists contact_intros_contact_b_idx        on public.contact_intros (contact_b_id);
create index if not exists direct_message_typing_peer_idx      on public.direct_message_typing (peer_user_id);
create index if not exists direct_message_reactions_user_idx   on public.direct_message_reactions (user_id);
create index if not exists accord_proposals_proposed_by_idx    on public.accord_proposals (proposed_by);
create index if not exists accord_votes_user_idx               on public.accord_votes (user_id);
create index if not exists payment_requests_group_idx          on public.payment_requests (group_id);
create index if not exists payment_requests_settled_by_idx     on public.payment_requests (settled_by);
create index if not exists payment_requests_transaction_idx    on public.payment_requests (transaction_id);
create index if not exists vote_delegations_delegator_idx      on public.vote_delegations (delegator_id);
create index if not exists vote_delegations_delegate_user_idx  on public.vote_delegations (delegate_id);
create index if not exists group_posts_author_idx              on public.group_posts (author_id);
create index if not exists post_responses_user_idx             on public.post_responses (user_id);
create index if not exists removal_proposals_proposer_idx      on public.removal_proposals (proposer_id);
create index if not exists removal_proposals_target_idx        on public.removal_proposals (target_id);
create index if not exists removal_votes_voter_idx             on public.removal_votes (voter_id);
create index if not exists offerings_price_group_idx           on public.offerings (price_group_id);

-- Fresh statistics so the planner starts using the new indexes right away.
analyze public.members, public.transactions, public.group_events, public.contacts,
        public.contact_shared, public.contact_notifications, public.contact_selfies,
        public.attestations, public.location_shares, public.direct_messages,
        public.profiles, public.offerings;
