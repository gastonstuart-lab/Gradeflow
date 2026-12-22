import assert from 'node:assert/strict';
import {getFirestore} from 'firebase-admin/firestore';
import {isolatedEquipmentPilot} from '../lib/equipment_pilot_transactions.js';

export async function checkCustodySafety(app,users){
  const db=getFirestore(app),schoolKey='safety-school',root=db.doc('schools/'+schoolKey);
  let now=new Date('2026-12-10T08:15:00Z');
  const run=isolatedEquipmentPilot(app,()=>now);
  const periods=Array.from({length:8},(_,i)=>({period:i+1,start:480+i*60,end:530+i*60}));
  await root.collection('equipmentPilot').doc('config').set({schemaVersion:1,enabled:true,timeZone:'UTC',periods,
    bookingStart:'2026-12-01',bookingEnd:'2026-12-31',closedDates:[],inventory:[
      {id:'IPAD-01',slot:'A01',type:'ipad',status:'ready'},
      {id:'IPAD-02',slot:'A02',type:'ipad',status:'ready'},
      {id:'LAPTOP-01',slot:'L01',type:'laptop',status:'ready'}]});
  for(const who of ['teacher-a','teacher-b']){
    await db.doc('communicationAccess/'+who).update({schoolKey});
    await root.collection('equipmentPilotGrants').doc(who).set({active:true,teacherId:who});
    await db.doc('users/'+who+'/classes/class-'+who).update({isArchived:false});
  }
  const command=(who,body)=>run(users[who],{schoolKey,...body});
  const reserve=(who,operationId,ps,ipad=1,laptop=0)=>command(who,{action:'reserve',operationId,
    date:'2026-12-10',periods:ps,classId:'class-'+who,quantities:{ipad,laptop}});
  const custody=(who,action,operationId,bookingId,deviceId,extra={})=>command(who,{action,operationId,bookingId,deviceId,...extra});
  const a=(await reserve('teacher-a','a',[1,2],1,1)).booking;
  const b=(await reserve('teacher-b','b',[1,2])).booking;
  const competing=await Promise.allSettled([
    custody('teacher-a','pickup','race-a',a.id,'IPAD-01'),custody('teacher-b','pickup','race-b',b.id,'IPAD-01')]);
  assert.equal(competing.filter(r=>r.status==='fulfilled').length,1);
  const winner=competing[0].status==='fulfilled'?'teacher-a':'teacher-b';
  const loser=winner==='teacher-a'?'teacher-b':'teacher-a';
  const win=winner==='teacher-a'?a:b,lose=loser==='teacher-a'?a:b;
  await custody(loser,'pickup','other-ipad',lose.id,'IPAD-02');
  await custody('teacher-a','pickup','mixed-laptop',a.id,'LAPTOP-01');
  await custody('teacher-a','return','partial',a.id,'LAPTOP-01',{condition:'good'});
  assert.equal((await root.collection('equipmentPilotBookings').doc(a.id).get()).data().status,'collected');
  const slots=await command('teacher-a',{action:'availability',date:'2026-12-10',periods:[1,2,3]});
  assert.deepEqual(slots.slots.map(s=>s.remaining.ipad),[0,0,0]);
  const late=(await reserve('teacher-a','future',[4],0,1)).booking;
  await assert.rejects(custody('teacher-a','pickup','too-early',late.id,'LAPTOP-01'),e=>e.code==='denied');
  // Preceding-period early pickup is blocked when another teacher reserved P3, then succeeds once P3 is free.
  const p3Block=(await reserve('teacher-b','p3-block',[3],0,1)).booking;
  now=new Date('2026-12-10T10:15:00Z');
  await assert.rejects(custody('teacher-a','pickup','early-blocked',late.id,'LAPTOP-01'),e=>e.code==='capacity');
  await command('teacher-b',{action:'cancel',operationId:'p3-block-cancel',bookingId:p3Block.id});
  await custody('teacher-a','pickup','early-ok',late.id,'LAPTOP-01');
  const earlyHold=(await root.collection('equipmentPilotCustody').doc('LAPTOP-01').get()).data();
  assert.equal(earlyHold.dueAt.toDate().toISOString(),'2026-12-10T11:50:00.000Z');
  await custody('teacher-a','return','early-ok-return',late.id,'LAPTOP-01',{condition:'good'});
  now=new Date('2026-12-10T08:15:00Z');
  await assert.rejects(custody(winner,'return','other-booking',lose.id,'IPAD-01',{condition:'good'}),e=>e.code==='denied');
  await custody(winner,'return','win-return',win.id,'IPAD-01',{condition:'good'});
  // Non-contiguous booking: return before the gap, then collect a fresh episode.
  const grouped=(await reserve('teacher-a','segments',[4,6])).booking;
  now=new Date('2026-12-10T11:15:00Z');
  await custody('teacher-a','pickup','segment-one',grouped.id,'IPAD-01');
  const first=(await root.collection('equipmentPilotCustody').doc('IPAD-01').get()).data();
  assert.equal(first.dueAt.toDate().toISOString(),'2026-12-10T11:50:00.000Z');
  await custody('teacher-a','return','segment-one-return',grouped.id,'IPAD-01',{condition:'good'});
  await assert.rejects(custody('teacher-a','pickup','repeat-same-segment',grouped.id,'IPAD-01'),e=>e.code==='conflict');
  now=new Date('2026-12-10T13:15:00Z');
  await custody('teacher-a','pickup','segment-two',grouped.id,'IPAD-01');
  const second=(await root.collection('equipmentPilotBookings').doc(grouped.id).get()).data().items[0];
  assert.equal(second.segment,6);assert.equal(second.history[0].segment,4);
  await custody('teacher-a','return','segment-two-return',grouped.id,'IPAD-01',{condition:'locked'});
  assert.equal((await root.collection('equipmentPilotBookings').doc(grouped.id).get()).data().status,'completed');
  console.log('PASS custody safety: competing pickup, partial mixed return, multi-period counts, future pickup denial, separate collection groups and locked quarantine');
}
