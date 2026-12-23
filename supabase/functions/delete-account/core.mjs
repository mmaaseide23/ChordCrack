// ChordCrack self-only account deletion. No logging of credentials or identity data.
export class Failure extends Error { constructor(code, status=503) { super(code); this.code=code; this.status=status; } }
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function appleSubject(user) {
  if(!Array.isArray(user.identities) || user.identities.some(i=>!i || typeof i.provider!=='string')) throw new Failure('deletion_unavailable');
  const ids=user.identities.filter(i=>i.provider==='apple');
  const appleMetadata=user.app_metadata?.provider==='apple' || user.app_metadata?.providers?.includes('apple');
  if(ids.length===0) {if(appleMetadata) throw new Failure('deletion_unavailable');return null;}
  if(ids.length!==1 || typeof ids[0].identity_data?.sub!=='string' || !ids[0].identity_data.sub) throw new Failure('deletion_unavailable');
  return ids[0].identity_data.sub;
}
async function boundedBody(request) {
 const reader=request.body?.getReader(); if(!reader) throw new Failure('invalid_request',400);
 const chunks=[];let size=0;
 try {while(true) {const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>8192){await reader.cancel();throw new Failure('invalid_request',400);}chunks.push(value);}} finally {reader.releaseLock();}
 const all=new Uint8Array(size);let offset=0;for(const chunk of chunks){all.set(chunk,offset);offset+=chunk.length;}
 try{return new TextDecoder('utf-8',{fatal:true}).decode(all);}catch{throw new Failure('invalid_request',400);}
}
export function createHandler(deps) {
 return async request=>{
  const reply=(status,data)=>new Response(JSON.stringify(data),{status,headers:{'content-type':'application/json','cache-control':'no-store'}});
  let user,lease;
  const receipt=(id,apple)=>({status:'deleted',user_id:id,auth_deleted:true,data_deleted:true,apple_revoked:apple});
  const requireTrue=value=>{if(value!==true)throw new Failure('deletion_incomplete');};
  try {
   if(request.method!=='POST') return reply(405,{error:'invalid_request'});
   if(!deps.enabled) throw new Failure('deletion_unavailable');
   if(!/^application\/json(?:;|$)/i.test(request.headers.get('content-type')??'')) throw new Failure('invalid_request',400);
   const auth=request.headers.get('authorization')??'';
   if(!/^Bearer [A-Za-z0-9._~-]{20,8192}$/.test(auth)) throw new Failure('unauthorized',401);
   const text=await boundedBody(request);
   let body; try {body=JSON.parse(text);} catch {throw new Failure('invalid_request',400);}
   if(!body || typeof body!=='object' || Array.isArray(body) || body.confirmation!=='DELETE' ||
     Object.keys(body).some(k=>!['confirmation','apple_authorization_code'].includes(k)) ||
     (body.apple_authorization_code!==undefined && (typeof body.apple_authorization_code!=='string' || body.apple_authorization_code.length<1 || body.apple_authorization_code.length>4096))) throw new Failure('invalid_request',400);
   const tokenHash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(auth)))).map(x=>x.toString(16).padStart(2,'0')).join('');
   try {user=await deps.authenticate(auth);} catch(error) {
    if(!(error instanceof Failure) || error.code!=='unauthorized') throw error;
    // Only possession of the exact previously validated bearer can recover a
    // short-lived receipt. This path NEVER deletes or mutates another account.
    const prior=await deps.recoverReceipt(tokenHash);
    if(!prior || !UUID.test(prior.user_id??'') || ![true,'not_required'].includes(prior.apple_revoked)) throw error;
    if(await deps.getUser(prior.user_id)!==null) throw error;
    requireTrue(await deps.verifyGone(prior.user_id));
    requireTrue(await deps.completeReceipt(tokenHash,prior.user_id));
    return reply(200,receipt(prior.user_id,prior.apple_revoked));
   }
   if(!user || !UUID.test(user.id??'')) throw new Failure('unauthorized',401);
   const subject=appleSubject(user);
   // Service-side schema/storage preflight, before initiating any irreversible step.
   requireTrue(await deps.preflight(user.id));
   lease=crypto.randomUUID();
   const state=await deps.begin(user.id,lease,subject);
   if(!state) throw new Failure('deletion_in_progress',409);
   if(typeof state!=='object' || typeof state.apple_revoked!=='boolean' || state.apple_subject!==subject) throw new Failure('deletion_incomplete');
   let appleRevoked='not_required';
   if(subject) {
    if(state.apple_subject!==subject) throw new Failure('apple_identity_mismatch',409);
    if(!state.apple_revoked) {
     let token;
     if(state.encrypted_token) token=await deps.decrypt(state.encrypted_token,user.id);
     else {
      if(!body.apple_authorization_code) throw new Failure('apple_reauthorization_required',409);
      const exchanged=await deps.exchangeApple(body.apple_authorization_code);
      // exchangeApple verifies signature, issuer, audience, expiry before returning subject.
      if(exchanged.subject!==subject) throw new Failure('apple_identity_mismatch',409);
      if(typeof exchanged.refresh_token!=='string' || !exchanged.refresh_token) throw new Failure('apple_unavailable');
      token=exchanged.refresh_token;
      await deps.saveToken(user.id,lease,await deps.encrypt(token,user.id));
     }
     await deps.revokeApple(token);
     await deps.markRevoked(user.id,lease);
    }
    appleRevoked=true;
   }
   // Fail closed if identity set changed; DB also blocks new identities while deleting.
   const current=await deps.getUser(user.id);
   if(!current || appleSubject(current)!==subject) throw new Failure('deletion_incomplete');
   requireTrue(await deps.cleanup(user.id,lease));
   requireTrue(await deps.prepareReceipt(tokenHash,user.id,lease,appleRevoked));
   await deps.deleteAuth(user.id);
   if(await deps.getUser(user.id)!==null) throw new Failure('deletion_incomplete');
   requireTrue(await deps.verifyGone(user.id));
   requireTrue(await deps.completeReceipt(tokenHash,user.id));
   return reply(200,receipt(user.id,appleRevoked));
  } catch(error) {
   if(user?.id && lease) {try {await deps.release(user.id,lease);} catch { /* safely expires; no log */ }}
   return reply(error instanceof Failure?error.status:503,{error:error instanceof Failure?error.code:'deletion_incomplete'});
  }
 };
}
