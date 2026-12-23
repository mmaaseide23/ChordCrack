-- PREPARED ONLY. Requires reviewed production schema/storage inventory and fixtures.
-- No live deployment is authorized by this file. No existing user rows deleted.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $$ BEGIN
 IF to_regprocedure('public.admin_delete_user(uuid)') IS NOT NULL AND (has_function_privilege('anon','public.admin_delete_user(uuid)','EXECUTE') OR has_function_privilege('authenticated','public.admin_delete_user(uuid)','EXECUTE')) THEN RAISE EXCEPTION 'Revoke unsafe legacy admin deletion first'; END IF;
 IF to_regprocedure('public.delete_user_account()') IS NOT NULL AND (has_function_privilege('anon','public.delete_user_account()','EXECUTE') OR has_function_privilege('authenticated','public.delete_user_account()','EXECUTE')) THEN RAISE EXCEPTION 'Revoke legacy lifecycle bypass first'; END IF;
END $$;
CREATE SCHEMA chordcrack_private;
REVOKE ALL ON SCHEMA chordcrack_private FROM PUBLIC,anon,authenticated;
CREATE TABLE chordcrack_private.account_deletions (
 user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 apple_subject text, encrypted_token text, apple_revoked boolean NOT NULL DEFAULT false,
 data_deleted boolean NOT NULL DEFAULT false,
 lease uuid, lease_until timestamptz,
 requested_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE chordcrack_private.account_deletions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chordcrack_private.account_deletions FROM PUBLIC,anon,authenticated;

-- Strict table manifest: inspect production before deployment rather than guess
-- what user-owned tables may contain. New public tables require a reviewed update.
CREATE FUNCTION chordcrack_private.assert_inventory(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE unexpected text; required text; scim_linked boolean;
BEGIN
 SELECT string_agg(c.relname,',') INTO unexpected FROM pg_catalog.pg_class c
 JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='public' AND c.relkind IN ('r','p') AND c.relname NOT IN
 ('user_stats','game_sessions','user_achievements','user_privacy_settings','friends','profile_avatars','achievements','daily_riff_results');
 IF unexpected IS NOT NULL THEN RAISE EXCEPTION 'Unreviewed public table inventory' USING ERRCODE='55000'; END IF;
 FOREACH required IN ARRAY ARRAY['user_stats','game_sessions','user_achievements','user_privacy_settings','friends','profile_avatars'] LOOP
  IF pg_catalog.to_regclass('public.'||required) IS NULL THEN RAISE EXCEPTION 'Required account table missing' USING ERRCODE='55000'; END IF;
 END LOOP;
 -- SCIM user linkage survives Auth deletion (SET NULL); do not erase it or
 -- claim completion. Missing/unexpected column shape raises and fails closed.
 IF pg_catalog.to_regclass('auth.scim_users') IS NOT NULL THEN
  EXECUTE 'SELECT EXISTS(SELECT 1 FROM auth.scim_users WHERE user_id=$1)' INTO scim_linked USING p_user;
  IF scim_linked THEN RAISE EXCEPTION 'SCIM account requires reviewed provisioning lifecycle' USING ERRCODE='55000'; END IF;
 END IF;
 -- ChordCrack currently has no user object uploads. Refuse rather than delete
 -- storage catalog records without deleting the underlying objects.
 IF EXISTS(SELECT 1 FROM storage.objects) OR EXISTS(SELECT 1 FROM storage.buckets) THEN
  RAISE EXCEPTION 'Storage cleanup implementation required' USING ERRCODE='55000';
 END IF;
END $$;
REVOKE ALL ON FUNCTION chordcrack_private.assert_inventory(uuid) FROM PUBLIC,anon,authenticated;

CREATE TABLE chordcrack_private.deletion_receipts (
 token_hash text PRIMARY KEY CHECK(token_hash ~ '^[a-f0-9]{64}$'),
 user_id uuid NOT NULL, apple_revoked boolean NOT NULL,
 completed boolean NOT NULL DEFAULT false, expires_at timestamptz NOT NULL DEFAULT now()+interval '24 hours'
);
ALTER TABLE chordcrack_private.deletion_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chordcrack_private.deletion_receipts FROM PUBLIC,anon,authenticated;

-- All user writes and deletion requests share the same advisory lock, so an old
-- in-flight write cannot commit after cleanup. Relationship IDs lock in order.
CREATE FUNCTION chordcrack_private.block_deleting_account_writes() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE row_data jsonb; ids uuid[]='{}'; u uuid; key text;
BEGIN
 FOREACH key IN ARRAY TG_ARGV LOOP
  IF TG_OP<>'INSERT' THEN row_data=to_jsonb(OLD); IF row_data->>key IS NOT NULL THEN ids=array_append(ids,(row_data->>key)::uuid); END IF; END IF;
  IF TG_OP<>'DELETE' THEN row_data=to_jsonb(NEW); IF row_data->>key IS NOT NULL THEN ids=array_append(ids,(row_data->>key)::uuid); END IF; END IF;
 END LOOP;
 IF TG_OP='DELETE' AND TG_TABLE_SCHEMA='auth' AND TG_TABLE_NAME='identities' AND
   coalesce(current_setting('chordcrack.final_auth_user',true),'') IN (SELECT x::text FROM unnest(ids) x) AND
   NOT EXISTS(SELECT 1 FROM auth.users WHERE id=(to_jsonb(OLD)->>'user_id')::uuid) THEN RETURN OLD; END IF;
 -- Cleanup may remove a relationship touching TWO deleting accounts. A
 -- service-only DELETE for its verified cleanup owner is safe for the entire
 -- relationship and must not acquire the other account's advisory lock.
 IF TG_OP='DELETE' AND coalesce((SELECT auth.role())='service_role',false) AND
   coalesce(current_setting('chordcrack.cleanup_user',true), '') IN (SELECT x::text FROM unnest(ids) x) AND
   EXISTS(SELECT 1 FROM chordcrack_private.account_deletions d WHERE d.user_id::text=current_setting('chordcrack.cleanup_user',true) AND d.lease_until>clock_timestamp() AND (d.apple_subject IS NULL OR d.apple_revoked)) THEN RETURN OLD; END IF;
 FOR u IN SELECT DISTINCT x FROM unnest(ids) x ORDER BY x LOOP
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,19112));
  IF NOT EXISTS(SELECT 1 FROM auth.users WHERE id=u) OR EXISTS(SELECT 1 FROM chordcrack_private.account_deletions WHERE user_id=u) THEN
   RAISE EXCEPTION 'Account deletion in progress' USING ERRCODE='55000';
  END IF;
 END LOOP;
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;
REVOKE ALL ON FUNCTION chordcrack_private.block_deleting_account_writes() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.user_stats FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('id');
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.game_sessions FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id');
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.user_achievements FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id');
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.user_privacy_settings FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id');
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.friends FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id','friend_id');
CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.profile_avatars FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id');
-- Prevent identity linking/unlinking during deletion. Final verified Auth
-- deletion installs a transaction-local exception only for its FK cascade.
CREATE TRIGGER account_deletion_identity_guard BEFORE INSERT OR UPDATE OR DELETE ON auth.identities FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes('user_id');
-- Serialize SCIM linking with deletion begin using the same user lock.
-- No SCIM records are deleted by this migration or account cleanup.
DO $$ BEGIN
 IF pg_catalog.to_regclass('auth.scim_users') IS NOT NULL THEN
  EXECUTE 'CREATE TRIGGER account_deletion_scim_guard BEFORE INSERT OR UPDATE OR DELETE ON auth.scim_users FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes(''user_id'')';
 END IF;
END $$;
CREATE FUNCTION chordcrack_private.final_auth_delete_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s chordcrack_private.account_deletions;
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(OLD.id::text,19112));
 SELECT * INTO s FROM chordcrack_private.account_deletions WHERE user_id=OLD.id;
 IF s.user_id IS NOT NULL THEN
  PERFORM chordcrack_private.assert_inventory(OLD.id);
  IF NOT s.data_deleted OR (s.apple_subject IS NOT NULL AND NOT s.apple_revoked) THEN RAISE EXCEPTION 'Deletion not ready'; END IF;
  PERFORM pg_catalog.set_config('chordcrack.final_auth_user',OLD.id::text,true);
 END IF;
 RETURN OLD;
END $$;
REVOKE ALL ON FUNCTION chordcrack_private.final_auth_delete_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER chordcrack_final_auth_delete BEFORE DELETE ON auth.users FOR EACH ROW EXECUTE FUNCTION chordcrack_private.final_auth_delete_guard();
DO $$ BEGIN
 IF to_regclass('public.daily_riff_results') IS NOT NULL THEN
  EXECUTE 'CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE OR DELETE ON public.daily_riff_results FOR EACH ROW EXECUTE FUNCTION chordcrack_private.block_deleting_account_writes(''user_id'')';
 END IF;
END $$;

CREATE FUNCTION public.cc_deletion_preflight(p_user uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 PERFORM chordcrack_private.assert_inventory(p_user); RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_begin(p_user uuid,p_lease uuid,p_apple_subject text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s chordcrack_private.account_deletions; current_apple text; apple_count integer;
BEGIN
 -- Match final Auth DELETE lock order: auth row, then per-account advisory.
 PERFORM 1 FROM auth.users WHERE id=p_user FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'Unknown account'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user::text,19112));
 PERFORM chordcrack_private.assert_inventory(p_user);
 SELECT count(*),min(identity_data->>'sub') INTO apple_count,current_apple FROM auth.identities WHERE user_id=p_user AND provider='apple';
 IF apple_count>1 OR (apple_count=1 AND current_apple IS NULL) OR current_apple IS DISTINCT FROM p_apple_subject THEN RAISE EXCEPTION 'Identity changed before deletion'; END IF;
 INSERT INTO chordcrack_private.account_deletions(user_id,apple_subject) VALUES(p_user,p_apple_subject) ON CONFLICT DO NOTHING;
 SELECT * INTO s FROM chordcrack_private.account_deletions WHERE user_id=p_user FOR UPDATE;
 IF s.apple_subject IS DISTINCT FROM p_apple_subject THEN RAISE EXCEPTION 'Apple identity changed'; END IF;
 IF s.lease_until>clock_timestamp() THEN RETURN NULL; END IF;
 UPDATE chordcrack_private.account_deletions SET lease=p_lease,lease_until=clock_timestamp()+interval '120 seconds' WHERE user_id=p_user RETURNING * INTO s;
 RETURN jsonb_build_object('apple_subject',s.apple_subject,'encrypted_token',s.encrypted_token,'apple_revoked',s.apple_revoked);
END $$;
CREATE FUNCTION public.cc_deletion_token(p_user uuid,p_lease uuid,p_token text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 IF length(p_token)>16384 OR length(p_token)<20 THEN RAISE EXCEPTION 'Invalid encrypted token'; END IF;
 UPDATE chordcrack_private.account_deletions SET encrypted_token=p_token WHERE user_id=p_user AND lease=p_lease AND lease_until>clock_timestamp() AND NOT apple_revoked;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lease lost'; END IF; RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_revoked(p_user uuid,p_lease uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 UPDATE chordcrack_private.account_deletions SET apple_revoked=true,encrypted_token=NULL WHERE user_id=p_user AND lease=p_lease AND lease_until>clock_timestamp() AND encrypted_token IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lease lost'; END IF; RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_release(p_user uuid,p_lease uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 UPDATE chordcrack_private.account_deletions SET lease=NULL,lease_until=NULL WHERE user_id=p_user AND lease=p_lease; RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_cleanup(p_user uuid,p_lease uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s chordcrack_private.account_deletions;
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user::text,19112));
 SELECT * INTO s FROM chordcrack_private.account_deletions WHERE user_id=p_user FOR UPDATE;
 IF s.user_id IS NULL OR s.lease IS DISTINCT FROM p_lease OR s.lease_until IS NULL OR s.lease_until<=clock_timestamp() OR (s.apple_subject IS NOT NULL AND NOT s.apple_revoked) THEN RAISE EXCEPTION 'Deletion not ready'; END IF;
 PERFORM chordcrack_private.assert_inventory(p_user);
 PERFORM pg_catalog.set_config('chordcrack.cleanup_user',p_user::text,true);
 DELETE FROM public.friends WHERE user_id=p_user OR friend_id=p_user;
 DELETE FROM public.profile_avatars WHERE user_id=p_user;
 DELETE FROM public.user_achievements WHERE user_id=p_user;
 DELETE FROM public.game_sessions WHERE user_id=p_user;
 DELETE FROM public.user_privacy_settings WHERE user_id=p_user;
 IF to_regclass('public.daily_riff_results') IS NOT NULL THEN EXECUTE 'DELETE FROM public.daily_riff_results WHERE user_id=$1' USING p_user; END IF;
 DELETE FROM public.user_stats WHERE id=p_user;
 PERFORM pg_catalog.set_config('chordcrack.cleanup_user','',true);
 UPDATE chordcrack_private.account_deletions SET data_deleted=true WHERE user_id=p_user;
 RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_verify(p_user uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE remains boolean;
BEGIN
 PERFORM chordcrack_private.assert_inventory(p_user);
 IF EXISTS(SELECT 1 FROM auth.users WHERE id=p_user) OR EXISTS(SELECT 1 FROM auth.identities WHERE user_id=p_user) OR EXISTS(SELECT 1 FROM chordcrack_private.account_deletions WHERE user_id=p_user) OR EXISTS(SELECT 1 FROM public.user_stats WHERE id=p_user) OR EXISTS(SELECT 1 FROM public.friends WHERE user_id=p_user OR friend_id=p_user) OR EXISTS(SELECT 1 FROM public.profile_avatars WHERE user_id=p_user) OR EXISTS(SELECT 1 FROM public.game_sessions WHERE user_id=p_user) OR EXISTS(SELECT 1 FROM public.user_achievements WHERE user_id=p_user) OR EXISTS(SELECT 1 FROM public.user_privacy_settings WHERE user_id=p_user) THEN RAISE EXCEPTION 'Deletion incomplete'; END IF;
 IF to_regclass('public.daily_riff_results') IS NOT NULL THEN EXECUTE 'SELECT EXISTS(SELECT 1 FROM public.daily_riff_results WHERE user_id=$1)' INTO remains USING p_user; IF remains THEN RAISE EXCEPTION 'Deletion incomplete'; END IF; END IF;
 RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_receipt_prepare(p_hash text,p_user uuid,p_lease uuid,p_apple boolean) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s chordcrack_private.account_deletions;
BEGIN
 SELECT * INTO s FROM chordcrack_private.account_deletions WHERE user_id=p_user FOR UPDATE;
 IF s.user_id IS NULL OR s.lease IS DISTINCT FROM p_lease OR s.lease_until IS NULL OR s.lease_until<=clock_timestamp() OR NOT s.data_deleted OR p_apple IS DISTINCT FROM (s.apple_subject IS NOT NULL AND s.apple_revoked) THEN RAISE EXCEPTION 'Receipt not ready'; END IF;
 DELETE FROM chordcrack_private.deletion_receipts WHERE expires_at<clock_timestamp();
 INSERT INTO chordcrack_private.deletion_receipts(token_hash,user_id,apple_revoked) VALUES(p_hash,p_user,p_apple)
 ON CONFLICT(token_hash) DO NOTHING;
 IF NOT EXISTS(SELECT 1 FROM chordcrack_private.deletion_receipts WHERE token_hash=p_hash AND user_id=p_user AND apple_revoked=p_apple) THEN RAISE EXCEPTION 'Receipt conflict'; END IF;
 RETURN true;
END $$;
CREATE FUNCTION public.cc_deletion_receipt_recover(p_hash text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('user_id',user_id,'apple_revoked',CASE WHEN apple_revoked THEN 'true'::jsonb ELSE to_jsonb('not_required'::text) END)
 FROM chordcrack_private.deletion_receipts WHERE token_hash=p_hash AND expires_at>clock_timestamp();
$$;
CREATE FUNCTION public.cc_deletion_receipt_complete(p_hash text,p_user uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 PERFORM public.cc_deletion_verify(p_user);
 UPDATE chordcrack_private.deletion_receipts SET completed=true WHERE token_hash=p_hash AND user_id=p_user AND expires_at>clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'Receipt unavailable'; END IF; RETURN true;
END $$;
DO $$ DECLARE f regprocedure; BEGIN
 FOR f IN SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'cc_deletion_%' LOOP
  EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,anon,authenticated',f);
  EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role',f);
 END LOOP;
END $$;
-- Read-only deployment assertion. No account functions are invoked.
-- Run after EVERY migration (including DROP/recreate), before enabling endpoint.
DO $$
DECLARE f record; required text;
BEGIN
 FOREACH required IN ARRAY ARRAY[
 'public.cc_deletion_preflight(uuid)',
 'public.cc_deletion_begin(uuid,uuid,text)',
 'public.cc_deletion_token(uuid,uuid,text)',
 'public.cc_deletion_revoked(uuid,uuid)',
 'public.cc_deletion_release(uuid,uuid)',
 'public.cc_deletion_cleanup(uuid,uuid)',
 'public.cc_deletion_verify(uuid)',
 'public.cc_deletion_receipt_prepare(text,uuid,uuid,boolean)',
 'public.cc_deletion_receipt_recover(text)',
 'public.cc_deletion_receipt_complete(text,uuid)',
 'chordcrack_private.assert_inventory(uuid)',
 'chordcrack_private.block_deleting_account_writes()',
 'chordcrack_private.final_auth_delete_guard()'
 ] LOOP
  IF to_regprocedure(required) IS NULL THEN RAISE EXCEPTION 'Required deletion function missing: %',required; END IF;
 END LOOP;
 FOR f IN SELECT p.oid,p.oid::regprocedure AS signature,p.proacl,p.proowner
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE (n.nspname='public' AND (p.proname LIKE 'cc\_deletion\_%' ESCAPE '\' OR p.proname IN ('admin_delete_user','delete_user_account')))
 OR n.nspname='chordcrack_private' LOOP
  IF has_function_privilege('anon',f.oid,'EXECUTE') OR has_function_privilege('authenticated',f.oid,'EXECUTE')
  OR EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'Unsafe effective deletion function privilege: %',f.signature;
  END IF;
 END LOOP;
END $$;
NOTIFY pgrst,'reload schema';
COMMIT;
