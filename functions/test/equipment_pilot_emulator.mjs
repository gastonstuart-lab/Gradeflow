import assert from 'node:assert/strict';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { isolatedEquipmentPilot, PILOT_PROJECT } from '../lib/equipment_pilot_transactions.js';

const app=initializeApp({projectId:PILOT_PROJECT});
let lessonNow=new Date('2026-12-10T08:15:00Z');
const run=isolatedEquipmentPilot(app,()=>lessonNow);
const db=getFirestore(app);
const root=db.collection('schools').doc('demo-school');
const day='2026-12-10';
import { seedTeachers } from './equipment_pilot_fixtures.mjs';
const users=await seedTeachers(app);
const reserve=(name,operationId,ps,ipad=1,laptop=0)=>run(users[name],{
  action:'reserve',schoolKey:'demo-school',operationId,date:day,periods:ps,classId:'class-'+name,quantities:{ipad,laptop}});
const cancel=(name,operationId,bookingId)=>run(users[name],{action:'cancel',schoolKey:'demo-school',operationId,bookingId});
const availability=(name,ps)=>run(users[name],{action:'availability',schoolKey:'demo-school',date:day,periods:ps});
const snapshot=(name,date=day)=>run(users[name],{action:'day',schoolKey:'demo-school',date});
const rejects=(code)=>e=>e?.code===code;
try {
  for(const name of ['inactive','ungranted','outside']) await assert.rejects(availability(name,[1]),rejects('denied'));
  await assert.rejects(run(undefined,{action:'availability',schoolKey:'demo-school',date:day,periods:[1]}),rejects('denied'));
  const teacherA=await snapshot('teacher-a');
  assert.equal(teacherA.lessons.length,8);
  assert.ok(teacherA.lessons.every(l=>l.classId==='class-teacher-a'));
  const teacherB=await snapshot('teacher-b');
  assert.ok(teacherB.lessons.every(l=>l.classId==='class-teacher-b'));
  assert.deepEqual((await snapshot('teacher-a','2026-12-11')).lessons,[]);
  // Ambiguous period mapping and archived class must not enable reservation.
  const timetableRef=db.doc('users/teacher-a/teacherTimetableSync/current');
  const tt=(await timetableRef.get()).data();
  const version=tt.versions[0];
  await timetableRef.update({versions:[{...version,lessons:[...version.lessons,
    {...version.lessons[0],classId:'class-teacher-b'}]}]});
  assert.ok(!(await snapshot('teacher-a')).lessons.some(l=>l.period===1));
  await assert.rejects(reserve('teacher-a','ambiguous',[1]),rejects('denied'));
  await timetableRef.set(tt);
  const classRef=db.doc('users/teacher-a/classes/class-teacher-a');
  await classRef.update({isArchived:true});
  assert.deepEqual((await snapshot('teacher-a')).lessons,[]);
  await assert.rejects(reserve('teacher-a','archived',[1]),rejects('denied'));
  await classRef.update({isArchived:false});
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
  assert.ok(viewA.bookings.every(b=>b.roster.every(s=>s.id==='student-teacher-a')));
  assert.ok(viewB.bookings.every(b=>b.roster.every(s=>s.id==='student-teacher-b')));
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
  const owner = winner.teacherId;
  const peer = owner === 'teacher-a' ? 'teacher-b' : 'teacher-a';
  const custody = (name, action, operationId, fields={}) => run(users[name], {
    schoolKey:'demo-school',bookingId:winner.id,deviceId:'IPAD-01',action,operationId,...fields});
  await assert.rejects(custody(peer,'pickup','steal'),rejects('denied'));
  await custody(owner,'pickup','collect');
  await custody(owner,'pickup','duplicate-scan');
  assert.equal((await root.collection('equipmentPilotCustody').get()).size,1);
  assert.equal((await availability(peer,[8])).slots[0].remaining.ipad,0);
  await assert.rejects(reserve(peer,'held-outside-period',[8]),rejects('capacity'));
  await assert.rejects(custody('outside','pickup','cross-school'),rejects('denied'));
  await getAuth(app).updateUser(owner,{disabled:true});
  await assert.rejects(availability(owner,[1]),rejects('denied'));
  await getAuth(app).updateUser(owner,{disabled:false});
  await assert.rejects(cancel(owner,'cancel-collected',winner.id),rejects('conflict'));
  await assert.rejects(custody(owner,'assign','wrong-roster',{studentId:'student-'+peer}),rejects('denied'));
  await db.doc('users/'+owner+'/classes/class-'+owner+'/students/removed').set({studentId:'removed',classId:'class-'+owner,isDeleted:true});
  await assert.rejects(custody(owner,'assign','removed-roster',{studentId:'removed'}),rejects('denied'));
  await custody(owner,'assign','assign-student',{studentId:'student-'+owner});
  await db.doc('users/'+owner+'/classes/class-'+owner).update({isArchived:true});
  await assert.rejects(custody(owner,'assign','archived-roster',{studentId:'student-'+owner}),rejects('denied'));
  await assert.rejects(custody(owner,'return','wrong-slot',{slot:'L01',condition:'good'}),rejects('conflict'));
  lessonNow=new Date('2026-12-10T16:00:00Z');
  assert.equal((await snapshot(owner)).bookings.find(b=>b.id===winner.id).items[0].overdue,true);
  const [returned] = await Promise.all([
    custody(owner,'return','return-damaged',{slot:'A01',condition:'damaged'}),
    custody(owner,'return','repeat-return',{slot:'A01',condition:'damaged'}),
  ]);
  assert.equal((await root.collection('equipmentPilotCustody').get()).size,0);
  const returns=await root.collection('equipmentPilotEvents').where('action','==','return').get();
  assert.equal(returns.size,1);assert.equal(returns.docs[0].data().overdue,true);
  assert.equal(returned.booking.status,'completed');
  assert.equal((await custody(owner,'pickup','collect')).booking.status,'completed');
  assert.equal((await snapshot(owner)).bookings.find(b=>b.id===winner.id).items[0].state,'returned');
  assert.equal((await availability(peer,[8])).slots[0].remaining.ipad,0);
  console.log('PASS: custody, roster ownership, slot verification, damaged-device quarantine, delayed pickup replay');
  console.log('PASS: authenticated concurrent last-unit reservation, atomic mixed/range booking, replay, ownership, membership, quarantine capacity, and direct-client denial');
  const {checkCustodySafety}=await import('./equipment_custody_safety.mjs');
  await checkCustodySafety(app,users);
  const {checkAdminInventory}=await import('./equipment_admin_inventory.mjs');
  await checkAdminInventory(app,users);
  const {checkTaipeiCalendar}=await import('./equipment_taipei_calendar.mjs');
  await checkTaipeiCalendar(app,users);
}finally{await deleteApp(app);}
