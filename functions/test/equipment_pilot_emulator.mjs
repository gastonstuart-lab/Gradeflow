import assert from 'node:assert/strict';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { isolatedEquipmentPilot, PILOT_PROJECT } from '../lib/equipment_pilot_transactions.js';

const app=initializeApp({projectId:PILOT_PROJECT});
const run=isolatedEquipmentPilot(app);
const db=getFirestore(app);
const root=db.collection('schools').doc('demo-school');
const day='2026-12-10';
const periods=Array.from({length:8},(_,i)=>({period:i+1,start:480+i*60,end:530+i*60}));
const users={};
async function teacher(name, {active=true,grant=true,school='demo-school'}={}) {
  const u=await getAuth(app).createUser({uid:name,email:name+'@example.invalid',password:'SyntheticOnly123!'});
  const r=await fetch('http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake',{
    method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({email:u.email,password:'SyntheticOnly123!',returnSecureToken:true})});
  assert.equal(r.status,200);
  users[name]=(await r.json()).idToken;
  await db.collection('communicationAccess').doc(name).set({active,schoolKey:school,role:'teacher'});
  if(grant) await root.collection('equipmentPilotGrants').doc(name).set({active:true,teacherId:name});
  await db.collection('users').doc(name).collection('classes').doc('class-'+name).set({teacherId:name,classId:'class-'+name});
  await db.collection('users').doc(name).collection('teacherTimetableSync').doc('current').set({
    ownerId:name,schemaVersion:1,selectedId:'selected',versions:[{id:'selected',lessons:periods.map(p=>({
      day:3,start:p.start,end:p.end,classId:'class-'+name}))}]});
}
const reserve=(name,operationId,ps,ipad=1,laptop=0)=>run(users[name],{
  action:'reserve',schoolKey:'demo-school',operationId,date:day,periods:ps,classId:'class-'+name,quantities:{ipad,laptop}});
const cancel=(name,operationId,bookingId)=>run(users[name],{action:'cancel',schoolKey:'demo-school',operationId,bookingId});
const availability=(name,ps)=>run(users[name],{action:'availability',schoolKey:'demo-school',date:day,periods:ps});
const snapshot=(name,date=day)=>run(users[name],{action:'day',schoolKey:'demo-school',date});
const rejects=(code)=>e=>e?.code===code;
try {
  await root.collection('equipmentPilot').doc('config').set({schemaVersion:1,enabled:true,periods,bookingStart:'2026-12-01',bookingEnd:'2026-12-31',closedDates:['2026-12-17'],
    inventory:[{id:'IPAD-01',type:'ipad',status:'ready'},{id:'LAPTOP-01',type:'laptop',status:'ready'},
      {id:'IPAD-02',type:'ipad',status:'quarantined'}]});
  await Promise.all([teacher('teacher-a'),teacher('teacher-b'),teacher('inactive',{active:false}),
    teacher('ungranted',{grant:false}),teacher('outside',{school:'other-school'})]);
  for(const name of ['inactive','ungranted','outside']) await assert.rejects(availability(name,[1]),rejects('denied'));
  await assert.rejects(run(undefined,{action:'availability',schoolKey:'demo-school',date:day,periods:[1]}),rejects('denied'));
  const simultaneous=await Promise.allSettled([reserve('teacher-a','race-a',[1]),reserve('teacher-b','race-b',[1])]);
  assert.equal(simultaneous.filter(x=>x.status==='fulfilled').length,1);
  assert.equal(simultaneous.filter(x=>x.status==='rejected'&&x.reason.code==='capacity').length,1);
  const winner=simultaneous.find(x=>x.status==='fulfilled').value.booking;
  assert.deepEqual((await availability('teacher-a',[1])).slots,[{period:1,remaining:{ipad:0,laptop:1}}]);
  await assert.rejects(reserve('teacher-a','all-or-nothing',[1,2],1,1),rejects('capacity'));
  assert.deepEqual((await availability('teacher-b',[2])).slots,[{period:2,remaining:{ipad:1,laptop:1}}]);
  assert.equal((await root.collection('equipmentPilotSlots').doc(day+'-p2').get()).exists,false);
  const mixed=await reserve('teacher-a','mixed',[2,3],1,1);
  const retry=await reserve('teacher-a','mixed',[3,2],1,1);
  assert.equal(retry.booking.id,mixed.booking.id);assert.equal(retry.replayed,true);
  await assert.rejects(reserve('teacher-a','mixed',[2],1,0),rejects('conflict'));
  await assert.rejects(cancel('teacher-b','bad-cancel',mixed.booking.id),rejects('denied'));
  await assert.rejects(run(users['teacher-a'],{action:'reserve',schoolKey:'demo-school',operationId:'bad-class',
    date:day,periods:[4],classId:'class-teacher-b',quantities:{ipad:1,laptop:0}}),rejects('denied'));
  await assert.rejects(reserve('teacher-a','bad-quantity',[4],-1,1),rejects('invalid'));
  await assert.rejects(reserve('teacher-a','bad-period',[9]),rejects('invalid'));
  const released=await cancel('teacher-a','cancel-mixed',mixed.booking.id);
  assert.equal(released.booking.status,'cancelled');
  assert.equal((await reserve('teacher-a','mixed',[2,3],1,1)).booking.status,'cancelled');
  assert.equal((await cancel('teacher-a','cancel-mixed',mixed.booking.id)).replayed,true);
  assert.deepEqual((await availability('teacher-a',[2,3])).slots,
    [2,3].map(period=>({period,remaining:{ipad:1,laptop:1}})));
  assert.ok(winner.id);
  const viewA=await snapshot('teacher-a'), viewB=await snapshot('teacher-b');
  assert.equal(viewA.slots.length,8);
  assert.deepEqual(viewA.slots,viewB.slots);
  assert.equal(viewA.bookingOpen,true);
  assert.ok(viewA.bookings.every(b=>b.teacherId==='teacher-a'));
  assert.ok(viewB.bookings.every(b=>b.teacherId==='teacher-b'));
  assert.ok(viewA.bookings.some(b=>b.id===mixed.booking.id&&b.status==='cancelled'));
  assert.equal(viewA.bookings.length+viewB.bookings.length,2);
  assert.equal((await snapshot('teacher-a','2026-12-17')).bookingOpen,false);
  for(const closedDate of ['2026-12-17','2027-01-07']){
    await assert.rejects(run(users['teacher-a'],{action:'reserve',schoolKey:'demo-school',operationId:'closed-'+closedDate,
      date:closedDate,periods:[4],classId:'class-teacher-a',quantities:{ipad:1,laptop:0}}),rejects('denied'));
  }
  await assert.rejects(snapshot('outside'),rejects('denied'));
  await assert.rejects(run(users['teacher-a'],{action:'day',schoolKey:'demo-school',date:day,teacherId:'teacher-b'}),rejects('invalid'));
  const url='http://127.0.0.1:18186/v1/projects/'+PILOT_PROJECT+'/databases/(default)/documents/schools/demo-school/equipmentPilotSlots/'+day+'-p1';
  for(const method of ['GET','PATCH','DELETE']){
    const response=await fetch(url,{method,headers:{Authorization:'Bearer '+users['teacher-a'],'Content-Type':'application/json'},
      ...(method==='PATCH'?{body:JSON.stringify({fields:{tamper:{stringValue:'x'}}})}:{})});
    assert.equal(response.status,403);
  }
  const events=await root.collection('equipmentPilotEvents').get();
  assert.equal(events.size,3);
  console.log('PASS: authenticated concurrent last-unit reservation, atomic mixed/range booking, replay, ownership, membership, quarantine capacity, and direct-client denial');
}finally{await deleteApp(app);}
