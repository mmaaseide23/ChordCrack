import {test} from 'node:test';import assert from 'node:assert/strict';
const user={id:'11111111-1111-4111-8111-111111111111',identities:[{provider:'email'}]};
const env={SUPABASE_URL:'https://fixture.supabase.co',SUPABASE_SERVICE_ROLE_KEY:'synthetic-service-only',CHORDCRACK_DELETION_ENABLED:'true'};
let handler,gone=false,receipt=null;const calls=[];
globalThis.Deno={env:{get:key=>env[key]},serve:h=>{handler=h;}};
globalThis.fetch=async(url,options)=>{
 assert(url.startsWith(env.SUPABASE_URL));assert.equal(options.redirect,'error');assert.equal(options.headers.apikey,env.SUPABASE_SERVICE_ROLE_KEY);
 const path=new URL(url).pathname;calls.push(path);
 if(path==='/auth/v1/user')return gone?Response.json({},{status:401}):Response.json(user);
 assert.equal(options.headers.authorization,'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY);
 if(path.startsWith('/auth/v1/admin/users/')){assert(path.endsWith(user.id));if(options.method==='DELETE'){assert.deepEqual(JSON.parse(options.body),{should_soft_delete:false});gone=true;return Response.json({});}return gone?Response.json({},{status:404}):Response.json(user);}
 const args=JSON.parse(options.body);if(args.p_user)assert.equal(args.p_user,user.id);
 if(path.endsWith('cc_deletion_begin'))return Response.json({apple_subject:null,apple_revoked:false});
 if(path.endsWith('cc_deletion_receipt_prepare')){receipt={user_id:args.p_user,apple_revoked:'not_required',hash:args.p_hash};return Response.json(true);}
 if(path.endsWith('cc_deletion_receipt_recover'))return Response.json(receipt?.hash===args.p_hash?receipt:null);
 return Response.json(true);
};
await import('../supabase/functions/delete-account/index.ts');
const request=()=>new Request('https://app.invalid/delete',{method:'POST',headers:{authorization:'Bearer synthetic-session-token-0001','content-type':'application/json'},body:JSON.stringify({confirmation:'DELETE'})});
test('runtime adapter binds auth, service RPCs and Auth delete, then recovers lost receipt',async()=>{const r=await handler(request());assert.equal(r.status,200);const body=await r.json();assert.equal(body.user_id,user.id);assert.equal(body.apple_revoked,'not_required');assert(gone);assert(!JSON.stringify(body).includes('synthetic-service'));const recovered=await handler(request());assert.equal(recovered.status,200);assert.deepEqual(await recovered.json(),body);assert.equal(calls.filter(x=>x.endsWith('cc_deletion_cleanup')).length,1);});
