import assert from 'node:assert/strict';
const project='demo-gradeflow-stage2a';
const base=`http://127.0.0.1:18185/v1/projects/${project}/databases/(default)/documents`;
const request=(path,token,method='GET',fields)=>fetch(`${base}/${path}`,{method,headers:{...(token?{Authorization:`Bearer ${token}`}:{ }), 'Content-Type':'application/json'},...(fields?{body:JSON.stringify({fields})}:{})});
async function user(email){const r=await fetch('http://127.0.0.1:19095/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password:'SyntheticOnly123!',returnSecureToken:true})});assert.equal(r.status,200);return r.json();}
const a=await user('owner@example.invalid'), b=await user('other@example.invalid');
const book=`gradingPeriodBooks/${a.localId}/classes/synthetic`;
for(const path of [book,`${book}/periods/sealed`,`${book}/operations/op`,`${book}/rollovers/op`]) assert.equal((await request(path,'owner','PATCH',{label:{stringValue:'synthetic'}})).status,200);
for(const path of [book,`${book}/periods/sealed`]){
 assert.equal((await request(path,a.idToken)).status,200);
 for(const token of [b.idToken,null])assert.equal((await request(path,token)).status,403);
 for(const method of ['PATCH','DELETE'])assert.equal((await request(path,a.idToken,method,method==='PATCH'?{label:{stringValue:'tamper'}}:undefined)).status,403);
}
for(const path of [`gradingPeriodBooks/${a.localId}/classes`,`${book}/periods`,`${book}/operations/op`,`${book}/rollovers/op`,`communicationAccess/${a.localId}`,'schools/demo/communicationChannels/general','schools/demo/notices/x'])assert.equal((await request(path,a.idToken)).status,403);
assert.equal((await request(`users/${a.localId}/classes/legacy`,a.idToken,'PATCH',{label:{stringValue:'synthetic'}})).status,200);
assert.equal((await request(`users/${a.localId}/classes/legacy`,b.idToken)).status,403);
// The personal shortcut library uses only the existing private owner namespace.
const links=`users/${a.localId}/personalLinks/library`;
const fields={ownerId:{stringValue:a.localId},schema:{integerValue:'1'},revision:{integerValue:'1'}};
assert.equal((await request(links,a.idToken,'PATCH',fields)).status,200);
assert.equal((await request(links,a.idToken)).status,200);
for(const token of [b.idToken,null]){
 for(const method of ['GET','PATCH','DELETE'])assert.equal((await request(links,token,method,method==='PATCH'?fields:undefined)).status,403);
 assert.equal((await request(`users/${a.localId}/personalLinks`,token)).status,403);
}
assert.equal((await request(`users/${b.localId}/personalLinks/library`,a.idToken,'PATCH',fields)).status,403);
assert.equal((await request(links,a.idToken,'DELETE')).status,200);
console.log('PASS: private links owner read/write; cross-owner and unauth read/list/create/update/delete denied');
console.log('PASS: candidate rules owner get, no list/write, private receipts, cross-owner/unauth denial, Communication closed, legacy ownership retained');
