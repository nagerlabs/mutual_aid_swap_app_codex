// firebase emulators:exec --project demo-elver --only auth,firestore "node scripts/emulator_reviews.mjs"
import assert from 'node:assert/strict';
const project = 'demo-elver';
const auth = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const db = process.env.FIRESTORE_EMULATOR_HOST;
for (const host of [auth,db]) assert.match(host, /^(localhost|127\.0\.0\.1):\d+$/);
assert.equal(process.env.GCLOUD_PROJECT,project);
const root = 'projects/'+project+'/databases/(default)/documents';
async function user(){
  const res = await fetch('http://'+auth+'/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo',{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({returnSecureToken:true})
  });
  assert.equal(res.status,200);
  return res.json();
}
const [owner,applicant,other] = await Promise.all([user(),user(),user()]);
const id = 'listing_'+applicant.localId;
async function write(path,data,actor,expected=200){
  const fields = Object.fromEntries(Object.entries(data).map(([k,v])=>[k,
    typeof v==='string'?{stringValue:v}:typeof v==='boolean'?{booleanValue:v}:{integerValue:String(v)}]));
  const write={update:{name:root+'/'+path,fields}};
  if(actor && !path.includes("/savedSearches/")) write.updateTransforms=[{fieldPath:'createdAt',setToServerValue:'REQUEST_TIME'}];
  const response=await fetch('http://'+db+'/v1/'+root+':commit',{
    method:'POST',headers:{Authorization:'Bearer '+(actor?.idToken??'owner'),'Content-Type':'application/json'},
    body:JSON.stringify({writes:[write]})
  });
  assert.equal(response.status,expected,path+' '+await response.text());
}
let seq=0;
const notify=(actor,to,stars,status,listingId='listing')=>write(
  'users/'+to.localId+'/notifications/review'+(++seq),
  {type:'help_completed',actorId:actor.localId,actorName:'Demo',listingId,
    applicationId:id,listingTitle:'Bike',stars,read:false},actor,status);
const seed=status=>write('applications/'+id,{status,ownerId:owner.localId,applicantId:applicant.localId,requestId:'listing'});
await seed('active');
await notify(owner,applicant,0,403);
await seed('completed');
await notify(owner,applicant,0,200);
await notify(applicant,owner,0,200);
await notify(owner,other,0,403);
await notify(other,applicant,0,403);
await notify(owner,applicant,0,403,'another');
await notify(owner,applicant,4,403);
await write('ratings/'+id+'_'+owner.localId,{stars:4,fromUid:owner.localId,toUid:applicant.localId});
await notify(owner,applicant,4,200);
await notify(owner,applicant,5,403);
await write('users/'+applicant.localId+'/blocks/'+owner.localId,{blocked:true});
await notify(owner,applicant,0,403);
console.log('10 completion notification checks passed');

async function history(actor,field,uid,expected){
  const res=await fetch('http://'+db+'/v1/'+root+':runQuery',{
    method:'POST',headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'ratings'}],limit:200,
      where:{fieldFilter:{field:{fieldPath:field},op:'EQUAL',value:{stringValue:uid}}}}})
  });
  assert.equal(res.status,expected);
  if(expected===200) assert.equal((await res.json()).filter(row=>row.document).length,1);
}
await history(owner,'fromUid',owner.localId,200);
await history(applicant,'toUid',applicant.localId,200);
await history(other,'fromUid',owner.localId,403);
await history(other,'toUid',applicant.localId,403);
console.log('4 review history query checks passed');

const savedPath = 'users/'+owner.localId+'/savedSearches/topic';
const date = new Date().toISOString();
const basic = {query:'',category:'all',kind:'all',createdAt:date,lastCheckedAt:date};
const local = {...basic,topic:'bike',city:'Eindhoven',country:'NL'};
await write(savedPath,basic,owner);
await write(savedPath,local,owner);
await write(savedPath,local,other,403);
await write(savedPath,{...local,topic:'invalid'},owner,403);
await write(savedPath,{...local,city:''},owner,403);
await write(savedPath,{...basic,city:'Eindhoven'},owner,403);
await write(savedPath,{...local,country:'invalid'},owner,403);
await write('requests/bike',{ownerId:other.localId,status:'open'});
const alert={type:'saved_search_match',actorId:owner.localId,actorName:'',listingId:'bike',
  applicationId:'',listingTitle:'Bike',stars:0,read:false};
await write('users/'+owner.localId+'/notifications/ss_listing_bike',alert,owner);
await write('users/'+applicant.localId+'/notifications/ss_listing_bike',alert,owner,403);
await write(savedPath,{...local,lastCheckedId:'listing_5'},owner);
await write(savedPath,{...local,lastCheckedId:''},owner);
await write(savedPath,{...local,lastCheckedId:'x'.repeat(201)},owner,403);
await write(savedPath,{...local,lastCheckedId:123},owner,403);
console.log('13 saved search checks passed');

// Membership changes must invalidate both a saved notification link and any
// subsequent attempt to issue a match from a retained page.
const scoped='requests/scoped';
const groupPath='communities/private-group';
await write(groupPath,{ownerId:owner.localId});
await write(scoped,{ownerId:other.localId,status:'open',communityId:'private-group',
  visibility:'community',createdAt:date});
async function openScoped(expected) {
  const response=await fetch('http://'+db+'/v1/'+root+'/'+scoped,{
    headers:{Authorization:'Bearer '+owner.idToken}});
  assert.equal(response.status,expected);
}
const scopedAlert={...alert,listingId:'scoped',listingTitle:''};
await openScoped(200);
await write('users/'+owner.localId+'/notifications/ss_listing_scoped',scopedAlert,owner);
await write(groupPath,{ownerId:other.localId});
await openScoped(403);
await write('users/'+owner.localId+'/notifications/ss_listing_stale',scopedAlert,owner,403);
console.log('4 membership and alert checks passed');

// Owner review uses two equalities, independently of the global feed cursor.
const room='owner-review';
const reviewRows=Array.from({length:10},(_,i)=>room+'_guest'+i);
await Promise.all(reviewRows.map((key,i)=>write('applications/'+key,{
  requestId:room,ownerId:owner.localId,applicantId:'guest'+i,
  status:i===9?'active':i===8?'withdrawn':i%2?'chatting':'pending',createdAt:date
})));
async function reviewList(actor,status){
  const filters=Object.entries({ownerId:owner.localId,requestId:room}).map(([fieldPath,stringValue])=>
    ({fieldFilter:{field:{fieldPath},op:'EQUAL',value:{stringValue}}}));
  const res=await fetch('http://'+db+'/v1/'+root+':runQuery',{
    method:'POST',headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'applications'}],where:{compositeFilter:{op:'AND',filters}}}})
  });
  assert.equal(res.status,status);
  if(status===200) assert.equal((await res.json()).filter(row=>row.document).length,10);
}
async function updateRows(actor,ids,status,expected){
  const writes=ids.map(key=>({update:{name:root+'/applications/'+key,fields:{status:{stringValue:status}}},updateMask:{fieldPaths:['status']}}));
  const res=await fetch('http://'+db+'/v1/'+root+':commit',{
    method:'POST',headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},body:JSON.stringify({writes})
  });
  assert.equal(res.status,expected,await res.text());
}
await reviewList(owner,200);
await reviewList(other,403);
await updateRows(other,reviewRows.slice(0,8),'waitlisted',403);
await updateRows(owner,reviewRows.slice(0,8),'waitlisted',200);
await updateRows(owner,reviewRows.slice(8,9),'waitlisted',403);
await updateRows(owner,reviewRows.slice(9),'not_selected',403);
await updateRows(owner,reviewRows.slice(0,8),'not_selected',200);
console.log('7 owner review and batch checks passed');

// Cancellation is distinct from closing recruitment. Only the owner can
// cancel an open group, and a participant cannot turn it into a completion.
const eventPath='requests/listing';
const event={ownerId:owner.localId,status:'open',groupActivity:true,capacity:4,
  title:'Meetup',description:'Group',offerCategory:'other',createdAt:'2026-12-01',
  expiresAt:'2030-01-01'};
async function changeEvent(actor,status,expected) {
  const update={name:root+'/'+eventPath,fields:{status:{stringValue:status}}};
  const res=await fetch('http://'+db+'/v1/'+root+':commit',{
    method:'POST',headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},
    body:JSON.stringify({writes:[{update,updateMask:{fieldPaths:['status']}}]})
  });
  assert.equal(res.status,expected,status+' '+await res.text());
}
await write(eventPath,{...event,groupActivity:false});
await changeEvent(owner,'cancelled',403);
await write(eventPath,event);
await seed('active');
await changeEvent(other,'cancelled',403);
await changeEvent(owner,'cancelled',200);
await changeEvent(owner,'completed',403);
const cancellation={type:'event_cancelled',actorId:owner.localId,actorName:'Demo',
  listingId:'listing',applicationId:'',listingTitle:'Meetup',stars:0,read:false};
// The review scenario above left applicant blocking the owner.
await write('users/'+applicant.localId+'/notifications/cancelled_listing_123',cancellation,owner,403);
const guest=await user();
await write('applications/listing_'+guest.localId,{status:'active',ownerId:owner.localId,
  applicantId:guest.localId,requestId:'listing'});
const noticePath='users/'+guest.localId+'/notifications/cancelled_listing_123';
await write(noticePath,cancellation,owner);
await write(noticePath,cancellation,owner,403);
await write('users/'+other.localId+'/notifications/cancelled_listing_123',cancellation,owner,403);
console.log('8 cancellation checks passed');

// Pilot aggregates use only public listings and never read private applications.
const moderator = await user();
await write('admins/'+moderator.localId, {enabled:true});
await write('requests/pilot_shared', {visibility:'public',ownerId:owner.localId});
await write('requests/pilot_private', {visibility:'community',communityId:'pilot',ownerId:owner.localId});
async function pilotQuery(collectionId, expected, where, actor=moderator) {
  const response = await fetch('http://'+db+'/v1/'+root+':runQuery', {
    method:'POST',
    headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},
    body:JSON.stringify({structuredQuery:{from:[{collectionId}],where,
      limit:collectionId==='communities'?201:1001}})
  });
  assert.equal(response.status,expected,collectionId);
  return response.json();
}
await pilotQuery('users',403,undefined,guest);
await pilotQuery('users',200);
await pilotQuery('communities',200);
await pilotQuery('applications',403);
await pilotQuery('requests',403);
const publicRows = await pilotQuery('requests',200,{fieldFilter:{
  field:{fieldPath:'visibility'},op:'EQUAL',value:{stringValue:'public'}
}});
assert.ok(publicRows.some(r=>r.document?.name.endsWith('/pilot_shared')));
assert.ok(!publicRows.some(r=>r.document?.name.endsWith('/pilot_private')));
console.log('6 pilot query checks passed');
