import {Failure} from './core.mjs';
const encode=x=>btoa(String.fromCharCode(...new Uint8Array(x))).replace(/=/g,'').replace(/\+/g,'-').replace(/\//g,'_');
const decode=x=>Uint8Array.from(atob(x.replace(/-/g,'+').replace(/_/g,'/')),c=>c.charCodeAt(0));
const bytes=x=>new TextEncoder().encode(x);
export function appleClient(config,fetcher=fetch,now=()=>Date.now()) {
 async function request(url,options) {
  let r; try {r=await fetcher(url,{...options,redirect:'error',signal:AbortSignal.timeout(10000)});} catch {throw new Failure('apple_unavailable');}
  if(!r.ok) throw new Failure('apple_unavailable');
  return r;
 }
 async function secret() {
  if(!config.team || !config.keyId || !config.client || !config.privateKey) throw new Failure('deletion_unavailable');
  const key=await crypto.subtle.importKey('pkcs8',decode(config.privateKey.replace(/-----[^-]+-----/g,'').replace(/\s/g,'')),{name:'ECDSA',namedCurve:'P-256'},false,['sign']);
  const t=Math.floor(now()/1000), head=encode(bytes(JSON.stringify({alg:'ES256',kid:config.keyId,typ:'JWT'})));
  const payload=encode(bytes(JSON.stringify({iss:config.team,iat:t,exp:t+300,aud:'https://appleid.apple.com',sub:config.client})));
  const input=head+'.'+payload;
  return input+'.'+encode(await crypto.subtle.sign({name:'ECDSA',hash:'SHA-256'},key,bytes(input)));
 }
 async function verify(jwt) {
  try {
   const parts=jwt.split('.'); if(parts.length!==3) throw 0;
   const h=JSON.parse(new TextDecoder().decode(decode(parts[0]))), p=JSON.parse(new TextDecoder().decode(decode(parts[1])));
   const time=Math.floor(now()/1000);
   if(h.alg!=='RS256' || typeof h.kid!=='string' || h.crit || p.iss!=='https://appleid.apple.com' || p.aud!==config.client || typeof p.sub!=='string' || !p.sub || !Number.isFinite(p.exp) || p.exp<=time || !Number.isFinite(p.iat) || p.iat>time+60 || p.iat<time-600 || (p.nbf!==undefined && p.nbf>time+60)) throw 0;
   const keys=await (await request('https://appleid.apple.com/auth/keys',{})).json();
   const matches=keys.keys.filter(k=>k.kid===h.kid && k.kty==='RSA' && k.alg==='RS256' && k.use==='sig'); if(matches.length!==1) throw 0;
   const key=await crypto.subtle.importKey('jwk',matches[0],{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['verify']);
   if(!await crypto.subtle.verify('RSASSA-PKCS1-v1_5',key,decode(parts[2]),bytes(parts[0]+'.'+parts[1]))) throw 0;
   return p.sub;
  } catch {throw new Failure('apple_unavailable');}
 }
 return {
  async exchange(code) {
   const response=await request('https://appleid.apple.com/auth/token',{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams({client_id:config.client,client_secret:await secret(),grant_type:'authorization_code',code})});
   const data=await response.json();
   return {subject:await verify(data.id_token),refresh_token:data.refresh_token};
  },
  async revoke(token) {
   await request('https://appleid.apple.com/auth/revoke',{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams({client_id:config.client,client_secret:await secret(),token,token_type_hint:'refresh_token'})});
  }
 };
}
export function tokenCipher(base64key) {
 const material=decode(base64key??''); if(material.length!==32) throw new Failure('deletion_unavailable');
 const key=crypto.subtle.importKey('raw',material,'AES-GCM',false,['encrypt','decrypt']);
 return {
  async encrypt(value,uid) {const iv=crypto.getRandomValues(new Uint8Array(12)); return encode(iv)+'.'+encode(await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:bytes('chordcrack:'+uid)},await key,bytes(value)));},
  async decrypt(value,uid) {const [iv,cipher,...rest]=value.split('.'); if(rest.length) throw new Failure('deletion_unavailable');return new TextDecoder().decode(await crypto.subtle.decrypt({name:'AES-GCM',iv:decode(iv),additionalData:bytes('chordcrack:'+uid)},await key,decode(cipher)));}
 };
}
