import assert from 'node:assert/strict';
import {getFirestore} from 'firebase-admin/firestore';
import {isolatedEquipmentPilot} from '../lib/equipment_pilot_transactions.js';
import {schoolClock} from '../lib/equipment_pilot_custody.js';

/** Fictional school and lesson boundaries. No real school data or timetable. */
export async function checkTaipeiCalendar(app,users) {
  const db=getFirestore(app),schoolKey='taipei-calendar-rehearsal';
  const root=db.doc('schools/'+schoolKey);
  const periods=Array.from({length:8},(_,i)=>({period:i+1,start:480+i*60,end:530+i*60}));
  const config={schemaVersion:1,enabled:true,timeZone:'Asia/Taipei',periods,
    bookingStart:'2026-12-01',bookingEnd:'2026-12-31',closedDates:['2026-12-17'],
    inventory:[{id:'TAIPEI-IPAD-01',type:'ipad',slot:'TA01',status:'ready'}]};
  await root.collection('equipmentPilot').doc('config').set(config);
  for(const who of ['teacher-a','teacher-b']) {
    await db.doc('communicationAccess/'+who).update({schoolKey});
    await root.collection('equipmentPilotGrants').doc(who).set({active:true,teacherId:who});
    await db.doc('users/'+who+'/classes/class-'+who).update({isArchived:false});
  }
  let now=new Date('2026-12-09T15:59:59Z');
  const run=isolatedEquipmentPilot(app,()=>now);
  assert.equal(schoolClock(config,now).day,'2026-12-09');
  now=new Date('2026-12-09T16:00:00Z');
  assert.deepEqual(schoolClock(config,now),{day:'2026-12-10',minute:0,second:0});
  // DST arithmetic is tested on a separate fictitious timezone, not Taiwan.
  const dst={timeZone:'America/New_York'};
  assert.equal(schoolClock(dst,new Date('2026-03-08T12:00:00Z')).minute,480);
  assert.equal(schoolClock(dst,new Date('2026-11-01T13:00:00Z')).minute,480);
  const command=(who,body)=>run(users[who],{schoolKey,...body});
  const reject=code=>e=>e?.code===code;
  const reserve=(who,operationId,date='2026-12-10')=>command(who,{
    action:'reserve',operationId,date,periods:[1],classId:'class-'+who,quantities:{ipad:1,laptop:0}});
  await assert.rejects(reserve('teacher-a','holiday','2026-12-17'),reject('denied'));
  await assert.rejects(reserve('teacher-a','out-of-window','2027-01-07'),reject('denied'));
  const booked=(await reserve('teacher-a','taipei-reserve')).booking;
  await assert.rejects(reserve('teacher-b','competing'),reject('capacity'));
  const pickup=operationId=>command('teacher-a',{action:'pickup',operationId,
    bookingId:booked.id,deviceId:'TAIPEI-IPAD-01'});
  now=new Date('2026-12-09T23:59:59Z');
  await assert.rejects(pickup('early-pickup'),reject('denied'));
  now=new Date('2026-12-10T00:00:00Z');
  await pickup('on-time-pickup');
  const hold=await root.collection('equipmentPilotCustody').doc('TAIPEI-IPAD-01').get();
  assert.equal(hold.data().dueAt.toDate().toISOString(),'2026-12-10T00:50:00.000Z');
  now=new Date('2026-12-10T00:50:01Z');
  const view=await command('teacher-a',{action:'day',date:'2026-12-10'});
  assert.equal(view.bookings.find(b=>b.id===booked.id).items[0].overdue,true);
  await command('teacher-a',{action:'return',operationId:'taipei-return',
    bookingId:booked.id,deviceId:'TAIPEI-IPAD-01',slot:'TA01',condition:'good'});
  assert.equal((await root.collection('equipmentPilotCustody').get()).size,0);
  const peer=await command('teacher-b',{action:'availability',date:'2026-12-10',periods:[2]});
  assert.equal(peer.slots[0].remaining.ipad,1);
  console.log('PASS fictional Taipei calendar: local midnight, lesson start/deadline, closed dates, peer contention, overdue and verified return');
}
