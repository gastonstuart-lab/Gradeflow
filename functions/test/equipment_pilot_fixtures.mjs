import assert from 'node:assert/strict';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { isolatedEquipmentPilot } from '../lib/equipment_pilot_transactions.js';

export async function seedTeachers(app) {
  isolatedEquipmentPilot(app);
  const db=getFirestore(app);
  const root=db.collection('schools').doc('demo-school');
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
    await root.collection('equipmentPilotRoster').doc('student-'+name).set({classId:'class-'+name});
    if(grant) await root.collection('equipmentPilotGrants').doc(name).set({active:true,teacherId:name});
    await db.collection('users').doc(name).collection('classes').doc('class-'+name).set({teacherId:name,classId:'class-'+name});
    await db.doc('users/'+name+'/classes/class-'+name+'/students/student-'+name).set({studentId:'student-'+name,classId:'class-'+name});
    await db.collection('users').doc(name).collection('teacherTimetableSync').doc('current').set({
      ownerId:name,schemaVersion:1,selectedId:'selected',versions:[{id:'selected',lessons:periods.map(p=>({
        day:3,start:p.start,end:p.end,classId:'class-'+name}))}]});
  }
  await root.collection('equipmentPilot').doc('config').set({schemaVersion:1,enabled:true,timeZone:'UTC',periods,bookingStart:'2026-12-01',bookingEnd:'2026-12-31',closedDates:['2026-12-17'],
    inventory:[{id:'IPAD-01',slot:'A01',type:'ipad',status:'ready'},{id:'LAPTOP-01',slot:'L01',type:'laptop',status:'ready'},
      {id:'IPAD-02',type:'ipad',status:'quarantined'}]});
  await Promise.all([teacher('teacher-a'),teacher('teacher-b'),teacher('inactive',{active:false}),
    teacher('ungranted',{grant:false}),teacher('outside',{school:'other-school'})]);
  return users;
}
