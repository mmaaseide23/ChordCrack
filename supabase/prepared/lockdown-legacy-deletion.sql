-- READINESS HOTFIX: explicit authorization required before applying.
-- Restricts unsafe legacy RPCs; does not execute either function or delete data.
BEGIN;
REVOKE EXECUTE ON FUNCTION public.admin_delete_user(uuid) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.delete_user_account() FROM PUBLIC,anon,authenticated;
DO $$ BEGIN
 IF has_function_privilege('anon','public.admin_delete_user(uuid)','EXECUTE') OR
    has_function_privilege('authenticated','public.admin_delete_user(uuid)','EXECUTE') OR
    has_function_privilege('anon','public.delete_user_account()','EXECUTE') OR
    has_function_privilege('authenticated','public.delete_user_account()','EXECUTE') THEN
  RAISE EXCEPTION 'Legacy deletion permission remains via inherited grant';
 END IF;
END $$;
COMMIT;
-- Do not restore public grants as a routine rollback. They expose destructive
-- authority. The app now uses only the new verified endpoint when deployed.
