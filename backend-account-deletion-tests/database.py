#!/usr/bin/env python3
# Disposable fixtures only, Unix socket only, no production credentials/network.
import subprocess,tempfile,pathlib,json,time
H=pathlib.Path(__file__).resolve().parent; PG=pathlib.Path('/opt/homebrew/opt/postgresql@17/bin')
w=pathlib.Path(tempfile.mkdtemp(prefix='cc-delete-',dir='/tmp')); sock=w/'sock';sock.mkdir();data=w/'data'
def run(a):
 r=subprocess.run([str(x) for x in a],capture_output=True,text=True)
 if r.returncode: raise RuntimeError(r.stdout+r.stderr)
 return r.stdout.strip()
args=[PG/'psql','-X','-h',sock,'-p','59437','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-At']
def sql(s):return run(args+['-c',s])
def fails(s):
 r=subprocess.run([str(x) for x in args]+['-c',s],capture_output=True,text=True)
 assert r.returncode!=0, 'unexpected success: '+s
U='11111111-1111-4111-8111-111111111111'; V='22222222-2222-4222-8222-222222222222';L='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';L2='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
svc="SET request.jwt.claim.role='service_role'; SET ROLE service_role; "
app="SET request.jwt.claim.role='authenticated'; SET ROLE authenticated; "
started=False; n=0
try:
 run([PG/'initdb','-D',data,'-U','postgres','--auth-local=trust','--auth-host=reject','--no-locale'])
 run([PG/'pg_ctl','-D',data,'-l',w/'log','-o',f"-h '' -k '{sock}' -p 59437",'-w','start']);started=True
 run(args+['-f',H/'fixture.sql']);run(args+['-f',H.parent/'supabase/migrations/20261112010000_account_deletion.sql'])
 sql((H.parent/'supabase/migrations/20261223180700_private_preferences.sql').read_text())
 owner=app+f"SET request.jwt.claim.sub='{V}';"
 sql(owner+f"INSERT INTO user_privacy_settings VALUES ('{V}',true,false,true,true,false,now());")
 sql(owner+f"UPDATE user_privacy_settings SET marketing_emails=true WHERE user_id='{V}';")
 assert sql(owner+f"SELECT marketing_emails AND data_processing_consent AND updated_at IS NOT NULL FROM user_privacy_settings WHERE user_id='{V}';").endswith('t');n+=1
 assert sql(owner+f"SELECT share_stats AND marketing_emails IS NULL AND data_processing_consent IS NULL AND updated_at IS NULL FROM user_privacy_settings WHERE user_id='{U}';").endswith('t');n+=1
 fails(owner+"SELECT * FROM chordcrack_private.user_privacy_settings;")
 fails(owner+f"UPDATE user_privacy_settings SET marketing_emails=true WHERE user_id='{U}';")
 fails(owner+f"UPDATE user_privacy_settings SET user_id='{U}' WHERE user_id='{V}';")
 fails("SET ROLE anon;SELECT * FROM user_privacy_settings;");n+=4
 sql(owner+f"DELETE FROM user_privacy_settings WHERE user_id='{V}';")
 assert sql("SELECT count(*) FROM user_privacy_settings;")=='1';n+=1
 for role in ['anon','authenticated']:
  fails(f"SET ROLE {role};SELECT public.cc_deletion_begin('{U}','{L}',null);");n+=1
  fails(f"SET ROLE {role};SELECT * FROM chordcrack_private.account_deletions;");n+=1
 fails(svc+f"SELECT cc_deletion_cleanup('{V}','{L}');");n+=1
 assert sql(svc+f"SELECT cc_deletion_preflight('{U}');").endswith('t');n+=1
 sql('CREATE TABLE public.unknown_private_data(id uuid);');fails(svc+f"SELECT cc_deletion_preflight('{U}');");sql('DROP TABLE public.unknown_private_data;');n+=1
 sql(f"INSERT INTO storage.objects VALUES('{L}',NULL,'{U}');");fails(svc+f"SELECT cc_deletion_preflight('{U}');");sql('DELETE FROM storage.objects;');n+=1
 sql("INSERT INTO storage.buckets VALUES('empty');");fails(svc+f"SELECT cc_deletion_preflight('{U}');");sql('DELETE FROM storage.buckets;');n+=1
 sql(svc+f"SELECT cc_deletion_begin('{U}','{L}','apple-owner');");n+=1
 assert sql(svc+f"SELECT cc_deletion_begin('{U}','{L2}','apple-owner') IS NULL;").endswith('t');n+=1
 fails(svc+f"SELECT cc_deletion_cleanup('{U}','{L}');");n+=1
 fails(app+f"UPDATE user_stats SET username='write' WHERE id='{U}';");n+=1
 fails(f"INSERT INTO auth.identities VALUES('{L2}','{U}','apple','{{}}');");n+=1
 fails(f"DELETE FROM auth.identities WHERE user_id='{U}';");n+=1
 # Other user's unaffected writes remain possible.
 sql(app+f"UPDATE user_stats SET username='okay' WHERE id='{V}';");n+=1
 fails(svc+f"SELECT cc_deletion_token('{U}','{L2}','abcdefghijklmnopqrstuv');");n+=1
 sql(svc+f"SELECT cc_deletion_token('{U}','{L}','abcdefghijklmnopqrstuv');SELECT cc_deletion_revoked('{U}','{L}');SELECT cc_deletion_cleanup('{U}','{L}');");n+=1
 assert sql(f"SELECT count(*) FROM user_stats WHERE id='{V}';")=='1';n+=1
 fails(svc+f"SELECT cc_deletion_verify('{U}');");n+=1
 HSH='a'*64
 sql(svc+f"SELECT cc_deletion_receipt_prepare('{HSH}','{U}','{L}',true);");n+=1
 fails(svc+f"SELECT cc_deletion_receipt_complete('{HSH}','{U}');");n+=1
 sql(f"DELETE FROM auth.users WHERE id='{U}';");assert sql(svc+f"SELECT cc_deletion_verify('{U}');").endswith('t');n+=1
 assert sql(svc+f"SELECT cc_deletion_receipt_complete('{HSH}','{U}');").endswith('t');n+=1
 assert '"apple_revoked": true' in sql(svc+f"SELECT cc_deletion_receipt_recover('{HSH}');");n+=1
 fails(app+f"INSERT INTO user_stats VALUES('{U}','stale token');");n+=1
 fails(f"SET request.jwt.claim.role='service_role';INSERT INTO user_stats VALUES('{U}','stale service write');");n+=1
 # App write begun before deletion: deletion must wait for advisory lock,
 # then remove the committed write, not leave a late resurrection.
 proc=subprocess.Popen([str(x) for x in args]+['-c',app+f"BEGIN;UPDATE user_stats SET username='race' WHERE id='{V}';SELECT pg_sleep(1);COMMIT;"],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
 time.sleep(.2)
 start=time.monotonic();sql(svc+f"SELECT cc_deletion_begin('{V}','{L}',null);");assert time.monotonic()-start>.5
 out,err=proc.communicate();assert proc.returncode==0,err;n+=1
 sql(svc+f"SELECT cc_deletion_cleanup('{V}','{L}');");assert sql('SELECT count(*) FROM user_stats;')=='0';n+=1
 # Checked-in independent audit regressions: two connected deleting friends.
 A='33333333-3333-4333-8333-333333333333';B='44444444-4444-4444-8444-444444444444'
 sql(f"INSERT INTO auth.users VALUES('{A}'),('{B}');INSERT INTO user_stats VALUES('{A}','a'),('{B}','b');INSERT INTO friends VALUES('{L2}','{A}','{B}');")
 sql(svc+f"SELECT cc_deletion_begin('{A}','{L}',null);SELECT cc_deletion_begin('{B}','{L2}',null);")
 procs=[subprocess.Popen([str(x) for x in args]+['-c',svc+f"SELECT cc_deletion_cleanup('{u}','{l}');"],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True) for u,l in [(A,L),(B,L2)]]
 for proc in procs:
  out,err=proc.communicate(timeout=15);assert proc.returncode==0,err
 assert sql(f"SELECT count(*) FROM friends WHERE user_id IN('{A}','{B}') OR friend_id IN('{A}','{B}');")=='0';n+=1
 # Unlink first: stale Apple subject rejected without freezing account.
 C='55555555-5555-4555-8555-555555555555'
 sql(f"INSERT INTO auth.users VALUES('{C}');INSERT INTO user_stats VALUES('{C}','c');INSERT INTO auth.identities VALUES('{L2}','{C}','apple','{{\"sub\":\"c-apple\"}}');DELETE FROM auth.identities WHERE user_id='{C}';")
 fails(svc+f"SELECT cc_deletion_begin('{C}','{L}','c-apple');")
 assert sql(f"SELECT count(*) FROM chordcrack_private.account_deletions WHERE user_id='{C}';")=='0';n+=1
 # SCIM linkage must fail closed before freeze/revocation and never be deleted.
 D='66666666-6666-4666-8666-666666666666';E='77777777-7777-4777-8777-777777777777'
 sql(f"INSERT INTO auth.users VALUES('{D}'),('{E}');INSERT INTO auth.scim_users VALUES('{D}','{D}');")
 fails(svc+f"SELECT cc_deletion_preflight('{D}');");fails(svc+f"SELECT cc_deletion_begin('{D}','{L}',null);")
 assert sql(f"SELECT count(*) FROM chordcrack_private.account_deletions WHERE user_id='{D}';")=='0'
 assert sql(f"SELECT count(*) FROM auth.scim_users WHERE user_id='{D}';")=='1';n+=1
 # Other unlinked user works; after begin neither INSERT nor relink is allowed.
 sql(svc+f"SELECT cc_deletion_begin('{E}','{L}',null);")
 fails(f"INSERT INTO auth.scim_users VALUES('{E}','{E}');")
 fails(f"UPDATE auth.scim_users SET user_id='{E}' WHERE id='{D}';");n+=1
 # Link committed before begin is observed under the shared advisory lock.
 F='88888888-8888-4888-8888-888888888888';sql(f"INSERT INTO auth.users VALUES('{F}');")
 proc=subprocess.Popen([str(x) for x in args]+['-c',f"BEGIN;INSERT INTO auth.scim_users VALUES('{F}','{F}');SELECT pg_sleep(1);COMMIT;"],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
 time.sleep(.2);fails(svc+f"SELECT cc_deletion_begin('{F}','{L}',null);")
 out,err=proc.communicate(timeout=15);assert proc.returncode==0,err
 assert sql(f"SELECT count(*) FROM chordcrack_private.account_deletions WHERE user_id='{F}';")=='0';n+=1
 # Effective grants are a deployment invariant, not just source-text REVOKEs.
 gate=(H.parent/'supabase/prepared/verify-deletion-privileges.sql').read_text()
 sql(gate);n+=1
 sql('GRANT EXECUTE ON FUNCTION public.cc_deletion_preflight(uuid) TO authenticated;')
 fails(gate);sql('REVOKE EXECUTE ON FUNCTION public.cc_deletion_preflight(uuid) FROM authenticated;');n+=1
 # DROP/recreate restores PostgreSQL default PUBLIC EXECUTE even after revoke.
 definition=sql("SELECT pg_get_functiondef('public.cc_deletion_preflight(uuid)'::regprocedure);")
 sql('DROP FUNCTION public.cc_deletion_preflight(uuid);'+definition)
 assert sql("SELECT has_function_privilege('anon','public.cc_deletion_preflight(uuid)','EXECUTE');")=='t'
 fails(gate);n+=1
 sql('REVOKE ALL ON FUNCTION public.cc_deletion_preflight(uuid) FROM PUBLIC,anon,authenticated;GRANT EXECUTE ON FUNCTION public.cc_deletion_preflight(uuid) TO service_role;')
 sql(gate);n+=1
 print(json.dumps({'passed':n,'production_access':False,'tcp_listener':False,'cluster':str(w)}))
finally:
 if started: run([PG/'pg_ctl','-D',data,'-m','fast','-w','stop'])
