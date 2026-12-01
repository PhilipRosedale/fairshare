-- Performance, phase 1: faster access rules (RLS).
--
-- Two mechanical changes to every policy that used them. Who can see or
-- change what is exactly the same as before:
--
-- 1. auth.uid()  ->  (select auth.uid())
--    Bare auth.uid() is evaluated again for every row a query looks at.
--    Wrapped in a subquery, Postgres works it out once per query.
--
-- 2. is_group_member(g)  ->  g in (select public.my_active_group_ids())
--    is_group_member() is a separate function call for every row (a
--    SECURITY DEFINER function is never inlined), so listing a group of
--    2,000 members made 2,000 calls. my_active_group_ids() runs once per
--    query and each row is then checked against that short list.
--    is_group_member() itself stays, for the RPCs that still use it.
--
-- The older schema files (fairshare-schema.sql and friends) still create the
-- policies in their original form. If one of them is ever re-run, run this
-- file again afterwards.
--
-- Apply: supabase db query --linked -f sql/perf-rls.sql
-- Needs sql/perf-indexes.sql first (members_user_status_idx).

-- The groups the signed-in user is an active member of. Empty when signed out.
create or replace function public.my_active_group_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select m.group_id
  from public.members m
  where m.user_id = auth.uid()
    and m.status = 'active';
$$;

-- Policies apply to anon too (role "public"), so anon must be able to call
-- it; it returns nothing without a signed-in user.
revoke all on function public.my_active_group_ids() from public;
grant execute on function public.my_active_group_ids() to anon, authenticated, service_role;

-- ----- policies (generated from the live definitions, 97 policies) -----

begin;

alter policy "Active members can create accord proposals" on public.accord_proposals
  with check (((( SELECT auth.uid()) = proposed_by) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can view accord proposals" on public.accord_proposals
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Proposers can withdraw accord proposals" on public.accord_proposals
  using (((( SELECT auth.uid()) = proposed_by) AND (status = 'voting'::text)));

alter policy "Active members can vote on accords" on public.accord_votes
  with check (((( SELECT auth.uid()) = user_id) AND (EXISTS ( SELECT 1 FROM accord_proposals ap WHERE ((ap.id = accord_votes.accord_id) AND (ap.status = 'voting'::text) AND (ap.group_id IN ( SELECT public.my_active_group_ids())))))));

alter policy "Members can delete own accord votes" on public.accord_votes
  using ((( SELECT auth.uid()) = user_id));

alter policy "Members can update own accord votes" on public.accord_votes
  using ((( SELECT auth.uid()) = user_id));

alter policy "Members can view accord votes" on public.accord_votes
  using ((EXISTS ( SELECT 1 FROM accord_proposals ap WHERE ((ap.id = accord_votes.accord_id) AND (ap.group_id IN ( SELECT public.my_active_group_ids()))))));

alter policy "Active members can vote on amendments" on public.amendment_votes
  with check (((( SELECT auth.uid()) = user_id) AND (EXISTS ( SELECT 1 FROM amendments a WHERE ((a.id = amendment_votes.amendment_id) AND (a.status = 'voting'::text) AND (a.group_id IN ( SELECT public.my_active_group_ids())))))));

alter policy "Members can delete own amendment votes" on public.amendment_votes
  using ((( SELECT auth.uid()) = user_id));

alter policy "Members can update own amendment votes" on public.amendment_votes
  using ((( SELECT auth.uid()) = user_id));

alter policy "Members can view amendment votes" on public.amendment_votes
  using ((EXISTS ( SELECT 1 FROM amendments a WHERE ((a.id = amendment_votes.amendment_id) AND (a.group_id IN ( SELECT public.my_active_group_ids()))))));

alter policy "Active members can propose amendments" on public.amendments
  with check (((( SELECT auth.uid()) = proposed_by) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can view amendments" on public.amendments
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Proposers can withdraw amendments" on public.amendments
  using (((( SELECT auth.uid()) = proposed_by) AND (status = 'voting'::text)));

alter policy "Authenticated users can read app settings" on public.app_settings
  using ((( SELECT auth.uid()) IS NOT NULL));

alter policy "Authenticated users can read attestation types" on public.attestation_types
  using ((( SELECT auth.uid()) IS NOT NULL));

alter policy "Users can insert own attestations" on public.attestations
  with check (((( SELECT auth.uid()) = from_user_id) AND (from_user_id <> to_user_id) AND (EXISTS ( SELECT 1 FROM contacts WHERE ((contacts.user_id = ( SELECT auth.uid())) AND (contacts.contact_id = attestations.to_user_id))))));

alter policy blocked_users_select_own on public.blocked_users
  using ((blocker_id = ( SELECT auth.uid())));

alter policy "Active members can send chat" on public.chat_messages
  with check (((( SELECT auth.uid()) = user_id) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can read chat" on public.chat_messages
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Users can read own contact notifications" on public.contact_notifications
  using ((( SELECT auth.uid()) = to_user_id));

alter policy "Users insert own selfies" on public.contact_selfies
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Users read own selfies" on public.contact_selfies
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users delete own shared data" on public.contact_shared
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users manage own shared data" on public.contact_shared
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Users read shared with them" on public.contact_shared
  using (((( SELECT auth.uid()) = user_id) OR (( SELECT auth.uid()) = contact_id)));

alter policy "Users update own shared data" on public.contact_shared
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users insert own shares" on public.contact_shares
  with check ((( SELECT auth.uid()) = from_user_id));

alter policy "Users read received shares" on public.contact_shares
  using ((( SELECT auth.uid()) = to_user_id));

alter policy "Users can read own contacts" on public.contacts
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can update own contacts" on public.contacts
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can manage own device tokens" on public.device_push_tokens
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can delete own direct-message reaction" on public.direct_message_reactions
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can read reactions on own direct messages" on public.direct_message_reactions
  using ((EXISTS ( SELECT 1 FROM direct_messages dm WHERE ((dm.id = direct_message_reactions.message_id) AND ((dm.from_user_id = ( SELECT auth.uid())) OR (dm.to_user_id = ( SELECT auth.uid())))))));

alter policy "Users can set own direct-message reaction" on public.direct_message_reactions
  with check (((( SELECT auth.uid()) = user_id) AND (EXISTS ( SELECT 1 FROM direct_messages dm WHERE ((dm.id = direct_message_reactions.message_id) AND ((dm.from_user_id = ( SELECT auth.uid())) OR (dm.to_user_id = ( SELECT auth.uid()))))))));

alter policy "Users can update own direct-message reaction" on public.direct_message_reactions
  using ((( SELECT auth.uid()) = user_id))
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Users can read typing rows they participate in" on public.direct_message_typing
  using (((( SELECT auth.uid()) = user_id) OR (( SELECT auth.uid()) = peer_user_id)));

alter policy "Users can update own typing rows" on public.direct_message_typing
  using ((( SELECT auth.uid()) = user_id))
  with check (((( SELECT auth.uid()) = user_id) AND can_direct_message(peer_user_id)));

alter policy "Users can upsert own typing rows" on public.direct_message_typing
  with check (((( SELECT auth.uid()) = user_id) AND can_direct_message(peer_user_id)));

alter policy "Users can read own direct messages" on public.direct_messages
  using (((( SELECT auth.uid()) = from_user_id) OR (( SELECT auth.uid()) = to_user_id)));

alter policy "Users can send direct messages" on public.direct_messages
  with check (((( SELECT auth.uid()) = from_user_id) AND can_direct_message(to_user_id)));

alter policy "Active members can insert document history" on public.document_history
  with check ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Group members can view document history" on public.document_history
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Active members can endorse" on public.endorsements
  with check (((( SELECT auth.uid()) = endorser_id) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can view endorsements" on public.endorsements
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Members can unendorse" on public.endorsements
  using ((( SELECT auth.uid()) = endorser_id));

alter policy "Active members can create document" on public.group_documents
  with check ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Active members can update document" on public.group_documents
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Group members can view document" on public.group_documents
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Active members can log events" on public.group_events
  with check (((( SELECT auth.uid()) = actor_id) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can view events" on public.group_events
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Sponsors can insert invitations" on public.group_invitations
  with check ((( SELECT auth.uid()) = sponsor_id));

alter policy "Users can view own invitations" on public.group_invitations
  using (((( SELECT auth.uid()) = candidate_id) OR (( SELECT auth.uid()) = sponsor_id)));

alter policy "authors edit posts" on public.group_posts
  using ((author_id = ( SELECT auth.uid())))
  with check ((author_id = ( SELECT auth.uid())));

alter policy "members create posts" on public.group_posts
  with check (((author_id = ( SELECT auth.uid())) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "members read posts" on public.group_posts
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Authenticated users can create groups" on public.groups
  with check ((( SELECT auth.uid()) = created_by));

alter policy "Group creator or tally can update group" on public.groups
  using ((( SELECT auth.uid()) = created_by));

alter policy "Users can create own location shares" on public.location_shares
  with check ((( SELECT auth.uid()) = from_user_id));

alter policy "Users can delete own location shares" on public.location_shares
  using ((( SELECT auth.uid()) = from_user_id));

alter policy "Users can read own location shares" on public.location_shares
  using (((( SELECT auth.uid()) = from_user_id) OR (( SELECT auth.uid()) = to_user_id)));

alter policy "Users can update own location shares" on public.location_shares
  using ((( SELECT auth.uid()) = from_user_id));

alter policy "Users can delete own meet requests" on public.meet_requests
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can insert own meet requests" on public.meet_requests
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Users can read own meet requests" on public.meet_requests
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can update own meet requests" on public.meet_requests
  using ((( SELECT auth.uid()) = user_id))
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Group members can view members" on public.members
  using (((user_id = ( SELECT auth.uid())) OR (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Users can request to join groups" on public.members
  with check (((( SELECT auth.uid()) = user_id) AND (balance = (0)::numeric) AND ((status = 'pending'::text) OR ((status = 'active'::text) AND (EXISTS ( SELECT 1 FROM groups WHERE ((groups.id = members.group_id) AND (groups.created_by = ( SELECT auth.uid())))))))));

alter policy offerings_delete_own on public.offerings
  using ((user_id = ( SELECT auth.uid())));

alter policy "Creator or settler can view payment request" on public.payment_requests
  using (((( SELECT auth.uid()) = creator_id) OR (( SELECT auth.uid()) = settled_by)));

alter policy "members read responses" on public.post_responses
  using ((EXISTS ( SELECT 1 FROM group_posts p WHERE ((p.id = post_responses.post_id) AND (p.group_id IN ( SELECT public.my_active_group_ids()))))));

alter policy "members respond" on public.post_responses
  with check (((user_id = ( SELECT auth.uid())) AND (EXISTS ( SELECT 1 FROM group_posts p WHERE ((p.id = post_responses.post_id) AND (p.group_id IN ( SELECT public.my_active_group_ids())))))));

alter policy "members unrespond" on public.post_responses
  using ((user_id = ( SELECT auth.uid())));

alter policy "Users manage own profile_private" on public.profile_private
  using ((( SELECT auth.uid()) = user_id))
  with check ((( SELECT auth.uid()) = user_id));

alter policy "Users can insert own profile" on public.profiles
  with check ((( SELECT auth.uid()) = id));

alter policy "Users can read own profile" on public.profiles
  using ((id = ( SELECT auth.uid())));

alter policy "Users can read profiles of contacts" on public.profiles
  using ((id IN ( SELECT contacts.contact_id FROM contacts WHERE (contacts.user_id = ( SELECT auth.uid())))));

alter policy "Users can read profiles of group peers" on public.profiles
  using ((EXISTS ( SELECT 1 FROM members them WHERE ((them.user_id = profiles.id) AND (them.status = ANY (ARRAY['pending'::text, 'active'::text])) AND (them.group_id IN ( SELECT public.my_active_group_ids()))))));

alter policy "Users can update own profile" on public.profiles
  using ((( SELECT auth.uid()) = id));

alter policy "Users can manage own push subscriptions" on public.push_subscriptions
  using ((( SELECT auth.uid()) = user_id));

alter policy "Group members can view removal proposals" on public.removal_proposals
  using (((group_id IN ( SELECT public.my_active_group_ids())) OR (( SELECT auth.uid()) = target_id)));

alter policy "Group members can view removal votes" on public.removal_votes
  using ((EXISTS ( SELECT 1 FROM removal_proposals p WHERE ((p.id = removal_votes.proposal_id) AND ((p.group_id IN ( SELECT public.my_active_group_ids())) OR (( SELECT auth.uid()) = p.target_id))))));

alter policy reports_select_own on public.reports
  using ((reporter_id = ( SELECT auth.uid())));

alter policy "Active members can sponsor" on public.sponsorships
  with check (((( SELECT auth.uid()) = sponsor_id) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Sponsors and group members can view sponsorships" on public.sponsorships
  using (((sponsor_id = ( SELECT auth.uid())) OR (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Sponsors can update own sponsorships" on public.sponsorships
  using (((( SELECT auth.uid()) = sponsor_id) AND (status = 'pending'::text)));

alter policy "Group members can view transactions" on public.transactions
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Contacts can read shared locations" on public.user_locations
  using ((EXISTS ( SELECT 1 FROM location_shares ls WHERE ((ls.from_user_id = user_locations.user_id) AND (ls.to_user_id = ( SELECT auth.uid())) AND ((ls.expires_at IS NULL) OR (ls.expires_at > now()))))));

alter policy "Users can insert own location" on public.user_locations
  with check (((( SELECT auth.uid()) = user_id) AND ((NOT (EXISTS ( SELECT 1 FROM location_shares ls WHERE ((ls.from_user_id = ( SELECT auth.uid())) AND ((ls.expires_at IS NULL) OR (ls.expires_at > now())) AND (ls.source_instance_id IS NOT NULL))))) OR (EXISTS ( SELECT 1 FROM location_shares ls WHERE ((ls.from_user_id = ( SELECT auth.uid())) AND ((ls.expires_at IS NULL) OR (ls.expires_at > now())) AND (ls.source_instance_id = user_locations.source_instance_id)))))));

alter policy "Users can read own location" on public.user_locations
  using ((( SELECT auth.uid()) = user_id));

alter policy "Users can update own location" on public.user_locations
  using ((( SELECT auth.uid()) = user_id))
  with check (((( SELECT auth.uid()) = user_id) AND ((NOT (EXISTS ( SELECT 1 FROM location_shares ls WHERE ((ls.from_user_id = ( SELECT auth.uid())) AND ((ls.expires_at IS NULL) OR (ls.expires_at > now())) AND (ls.source_instance_id IS NOT NULL))))) OR (EXISTS ( SELECT 1 FROM location_shares ls WHERE ((ls.from_user_id = ( SELECT auth.uid())) AND ((ls.expires_at IS NULL) OR (ls.expires_at > now())) AND (ls.source_instance_id = user_locations.source_instance_id)))))));

alter policy "Members can view own vote delegations" on public.vote_delegations
  using ((delegator_id = ( SELECT auth.uid())));

alter policy "Group members can view vote rounds" on public.vote_rounds
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Active members can vote" on public.votes
  with check (((( SELECT auth.uid()) = user_id) AND (group_id IN ( SELECT public.my_active_group_ids()))));

alter policy "Group members can view votes" on public.votes
  using ((group_id IN ( SELECT public.my_active_group_ids())));

alter policy "Members can delete own votes" on public.votes
  using ((( SELECT auth.uid()) = user_id));

alter policy "Members can update own votes" on public.votes
  using ((( SELECT auth.uid()) = user_id));

commit;
