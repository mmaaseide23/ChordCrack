-- Read-only catalog audit. Confirm the ChordCrack dashboard project
-- before running. Contains no account rows, credentials or function invocation.
SELECT current_database(), n.nspname AS schema_name, c.relname AS table_name,
       p.conname, pg_get_constraintdef(p.oid) AS primary_key
FROM pg_constraint p JOIN pg_class c ON c.oid=p.conrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE p.contype='p' AND (n.nspname='public' OR (n.nspname='chordcrack_private' AND c.relname='user_privacy_settings'))
  AND c.relname IN ('user_stats','game_sessions','user_achievements',
                   'user_privacy_settings','profile_avatars','friends')
ORDER BY c.relname;

SELECT p.oid::regprocedure::text AS signature, r.rolname AS owner,
       p.prosecdef AS security_definer, p.proacl,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute,
       p.proconfig
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
JOIN pg_roles r ON r.oid=p.proowner
WHERE n.nspname='public' AND
      (p.prosecdef OR p.proname IN ('admin_delete_user','delete_user_account'))
ORDER BY signature;

SELECT r.rolname AS owner, COALESCE(n.nspname,'[global]') AS schema_name,
       d.defaclobjtype, d.defaclacl
FROM pg_default_acl d JOIN pg_roles r ON r.oid=d.defaclrole
LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
WHERE d.defaclobjtype='f' AND (n.nspname='public' OR d.defaclnamespace=0)
ORDER BY owner,schema_name;
