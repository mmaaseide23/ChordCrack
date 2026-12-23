import {createHandler,Failure} from './core.mjs';
import {appleClient,tokenCipher} from './apple.mjs';
// Standard Supabase server-only environment. NEVER embed service credentials in app.
const env=(key:string)=>Deno.env.get(key)??'';
const base=env('SUPABASE_URL'), service=env('SUPABASE_SERVICE_ROLE_KEY');
const enabled=env('CHORDCRACK_DELETION_ENABLED')==='true';
async function call(path:string,method='GET',body?:unknown,authorization=`Bearer ${service}`) {
 const r=await fetch(base+path,{method,headers:{apikey:service,authorization,'content-type':'application/json'},body:body===undefined?undefined:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(10000)});
 return r;
}
async function rpc(name:string,args:unknown) {
 const r=await call('/rest/v1/rpc/'+name,'POST',args); if(!r.ok) throw new Failure('deletion_incomplete');
 return await r.json();
}
async function getUser(id:string) {
 const r=await call('/auth/v1/admin/users/'+encodeURIComponent(id));
 // Only an explicit missing-user result is absence. Auth outages are not success.
 if(r.status===404) return null;
 if(!r.ok) throw new Failure('deletion_incomplete');
 return await r.json();
}
const apple=appleClient({team:env('CHORDCRACK_APPLE_TEAM_ID'),keyId:env('CHORDCRACK_APPLE_KEY_ID'),client:env('CHORDCRACK_APPLE_CLIENT_ID'),privateKey:env('CHORDCRACK_APPLE_PRIVATE_KEY')});
Deno.serve(createHandler({
 enabled:enabled && /^https:\/\/[a-z0-9]+\.supabase\.co$/.test(base) && !!service,
 async authenticate(authorization:string) {const r=await call('/auth/v1/user','GET',undefined,authorization); if(!r.ok) throw new Failure('unauthorized',401);return await r.json();},
 preflight:(id:string)=>rpc('cc_deletion_preflight',{p_user:id}),
 begin:(id:string,lease:string,subject:string|null)=>rpc('cc_deletion_begin',{p_user:id,p_lease:lease,p_apple_subject:subject}),
 saveToken:(id:string,lease:string,token:string)=>rpc('cc_deletion_token',{p_user:id,p_lease:lease,p_token:token}),
 markRevoked:(id:string,lease:string)=>rpc('cc_deletion_revoked',{p_user:id,p_lease:lease}),
 cleanup:(id:string,lease:string)=>rpc('cc_deletion_cleanup',{p_user:id,p_lease:lease}),
 release:(id:string,lease:string)=>rpc('cc_deletion_release',{p_user:id,p_lease:lease}),
 prepareReceipt:(hash:string,id:string,lease:string,apple:boolean|string)=>rpc('cc_deletion_receipt_prepare',{p_hash:hash,p_user:id,p_lease:lease,p_apple:apple===true}),
 recoverReceipt:(hash:string)=>rpc('cc_deletion_receipt_recover',{p_hash:hash}),
 completeReceipt:(hash:string,id:string)=>rpc('cc_deletion_receipt_complete',{p_hash:hash,p_user:id}),
 verifyGone:(id:string)=>rpc('cc_deletion_verify',{p_user:id}),
 encrypt:(token:string,id:string)=>tokenCipher(env('CHORDCRACK_APPLE_TOKEN_ENCRYPTION_KEY')).encrypt(token,id),
 decrypt:(token:string,id:string)=>tokenCipher(env('CHORDCRACK_APPLE_TOKEN_ENCRYPTION_KEY')).decrypt(token,id),
 exchangeApple:async(code:string)=>{tokenCipher(env('CHORDCRACK_APPLE_TOKEN_ENCRYPTION_KEY'));return await apple.exchange(code);},revokeApple:apple.revoke,getUser,
 async deleteAuth(id:string) {const r=await call('/auth/v1/admin/users/'+encodeURIComponent(id),'DELETE',{should_soft_delete:false});if(!r.ok) throw new Failure('deletion_incomplete');}
}));
