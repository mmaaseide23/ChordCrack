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
