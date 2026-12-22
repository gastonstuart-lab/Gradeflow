import assert from 'node:assert/strict';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {isolatedEquipmentPilot,PILOT_PROJECT} from '../lib/equipment_pilot_transactions.js';

export async function checkAdminInventory(app,users) {
  const db=getFirestore(app),schoolKey='admin-school',root=db.doc('schools/'+schoolKey);
  const run=isolatedEquipmentPilot(app,()=>new Date('2026-12-10T08:15:00Z'));
  const periods=Array.from({length:8},(_,i)=>({period:i+1,start:480+i*60,end:530+i*60}));
  await root.collection('equipmentPilot').doc('config').set({schemaVersion:1,enabled:true,timeZone:'UTC',periods,
    bookingStart:'2026-12-01',bookingEnd:'2026-12-31',closedDates:[],inventory:[
      {id:'IPAD-01',type:'ipad',slot:'A01',status:'ready'},
      {id:'LAPTOP-01',type:'laptop',slot:'L01',status:'ready'}]});
  async function admin(uid,{active=true,grant=true,school=schoolKey}={}) {
    const user=await getAuth(app).createUser({uid,email:uid+'@example.invalid',password:'SyntheticOnly123!'});
    const r=await fetch('http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake',{
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({
        email:user.email,password:'SyntheticOnly123!',returnSecureToken:true})});
    assert.equal(r.status,200);
    users[uid]=(await r.json()).idToken;
    await db.doc('communicationAccess/'+uid).set({active,schoolKey:school,role:'admin'});
    await root.collection('equipmentPilotAdminGrants').doc(uid).set({active:grant,adminId:uid});
  }
  await Promise.all([admin('equipment-admin-a'),admin('equipment-admin-b'),
    admin('equipment-admin-revoked',{grant:false}),admin('equipment-admin-inactive',{active:false}),
    admin('equipment-admin-outside',{school:'other-school'})]);
  await db.doc('communicationAccess/teacher-a').update({schoolKey});
  await root.collection('equipmentPilotGrants').doc('teacher-a').set({active:true,teacherId:'teacher-a'});
  await db.doc('users/teacher-a/classes/class-teacher-a').update({isArchived:false});
  const command=(who,body)=>run(users[who],{schoolKey,...body});
  const a='equipment-admin-a',b='equipment-admin-b';
  const deny=code=>e=>e?.code===code;
  const read=who=>command(who,{action:'adminInventory'});
  const overview=(who,date='2026-12-10')=>command(who,{action:'adminDay',date});
  const history=(who,deviceId='IPAD-01')=>command(who,{action:'adminItemHistory',deviceId});
  const mutation=(who,action,operationId,deviceId,extra={})=>command(who,{
    action,operationId,deviceId,reason:'Synthetic inventory check',...extra});
  const avail=(date='2026-12-10',periods=[1])=>command('teacher-a',{action:'availability',date,periods});
  const reserve=(operationId,date)=>command('teacher-a',{action:'reserve',operationId,date,
    periods:[1],classId:'class-teacher-a',quantities:{ipad:1,laptop:0}});
  for(const who of ['teacher-a','equipment-admin-revoked','equipment-admin-inactive','equipment-admin-outside'])
    { await assert.rejects(read(who),deny('denied')); await assert.rejects(history(who),deny('denied')); }
  assert.equal((await read(a)).inventory.length,2);
  await assert.rejects(command(a,{action:['adminInventory']}),deny('invalid'));
  await assert.rejects(command(a,{action:'adminInventory',adminId:b}),deny('invalid'));
  // An administrator does not implicitly receive teacher booking access.
  await assert.rejects(command(a,{action:'availability',date:'2026-12-10',periods:[1]}),deny('denied'));
  const add=(who,op,id)=>mutation(who,'adminAddItem',op,id,{type:'laptop',slot:'L02',condition:'good'});
  const race=await Promise.allSettled([add(a,'add-a','LAPTOP-02'),add(b,'add-b','LAPTOP-03')]);
  assert.equal(race.filter(x=>x.status==='fulfilled').length,1);
  assert.equal(race.filter(x=>x.status==='rejected'&&x.reason.code==='conflict').length,1);
  assert.equal((await avail()).slots[0].remaining.laptop,2);
  const winner=race[0].status==='fulfilled'?a:b;
  const op=winner===a?'add-a':'add-b',id=winner===a?'LAPTOP-02':'LAPTOP-03';
  assert.equal((await add(winner,op,id)).replayed,true);
  await assert.rejects(add(winner,op,'LAPTOP-04'),deny('conflict'));
  const future=(await reserve('future','2026-12-24')).booking;
  const block=(who,op)=>mutation(who,'adminSetUnavailable',op,'IPAD-01',{status:'maintenance'});
  await assert.rejects(block(a,'future-block'),e=>e.code==='capacity'&&e.message.includes('2026-12-24 period 1'));
  assert.equal((await root.collection('equipmentPilotBookings').doc(future.id).get()).data().status,'reserved');
  await command('teacher-a',{action:'cancel',operationId:'cancel-future',bookingId:future.id});
  await block(a,'maintenance');
  assert.equal((await avail()).slots[0].remaining.ipad,0);
  const repair=(who,op,slot='A01',condition='good')=>mutation(who,'adminRepair',op,'IPAD-01',{slot,condition});
  await assert.rejects(repair(a,'wrong-slot','L01'),deny('conflict'));
  await assert.rejects(repair(a,'bad-condition','A01','damaged'),deny('invalid'));
  await repair(a,'maintenance-release');
  const booking=(await reserve('today','2026-12-10')).booking;
  const custody=(action,operationId,extra={})=>command('teacher-a',{
    action,operationId,bookingId:booking.id,deviceId:'IPAD-01',...extra});
  await custody('pickup','collect');
  await custody('assign','history-assignment',{studentId:'student-teacher-a'});
  const heldHistory=await history(a);
  const daily=await overview(a);
  assert.equal(daily.slots.length,8);
  assert.equal(daily.outstanding.length,1);
  assert.equal(daily.outstanding[0].teacherId,'teacher-a');
  assert.equal(daily.outstanding[0].deviceId,'IPAD-01');
  assert.ok(daily.bookings.some(b=>b.id===booking.id));
  assert.ok(!JSON.stringify(daily).includes('studentId'));
  assert.ok(!JSON.stringify(daily).includes('student-teacher-a'));
  assert.equal((await overview(b,'2026-12-24')).outstanding.length,1);
  await assert.rejects(overview('teacher-a'),deny('denied'));
  await assert.rejects(overview('equipment-admin-outside'),deny('denied'));
  assert.equal(heldHistory.currentCustody.teacherId,'teacher-a');
  assert.equal(heldHistory.currentCustody.classId,'class-teacher-a');
  assert.deepEqual(heldHistory.currentCustody.periods,[1]);
  assert.equal(heldHistory.currentCustody.dueAt,'2026-12-10T08:50:00.000Z');
  assert.equal(heldHistory.currentCustody.overdue,false);
  assert.ok(heldHistory.events.some(e=>e.action==='assign'));
  assert.ok(!JSON.stringify(heldHistory).includes('student-teacher-a'));
  assert.ok(!JSON.stringify(heldHistory).includes('studentId'));
  assert.deepEqual((await read(a)).heldDeviceIds,['IPAD-01']);
  await assert.rejects(block(a,'held-block'),deny('conflict'));
  await custody('return','damaged',{condition:'damaged'});
  assert.equal((await read(a)).inventory.find(i=>i.id==='IPAD-01').status,'quarantined');
  const retries=await Promise.all([repair(a,'repair'),repair(a,'repair')]);
  assert.equal(retries.filter(x=>x.replayed).length,1);
  assert.equal((await avail('2026-12-10',[2])).slots[0].remaining.ipad,1);
  const repairedHistory=await history(b);
  assert.equal((await overview(b)).outstanding.length,0);
  assert.equal(repairedHistory.currentCustody,null);
  assert.ok(repairedHistory.events.some(e=>e.action==='return'&&e.condition==='damaged'&&e.placementVerified===false));
  assert.ok(repairedHistory.events.some(e=>e.action==='adminRepair'&&e.reason==='Synthetic inventory check'));
  assert.ok(repairedHistory.events.every(e=>typeof e.at==='string'&&e.actorId));
  await assert.rejects(history(b,'MISSING'),deny('conflict'));
  const events=await root.collection('equipmentPilotAdminEvents').get();
  assert.equal(events.size,4);
  assert.ok(events.docs.every(d=>d.data().at&&d.data().reason&&d.data().adminId));
  const category=(who,operationId,label)=>command(who,{action:'adminSaveCategory',operationId,categoryId:'pencil_set',label,reason:'Synthetic resource category'});
  await assert.rejects(category('teacher-a','teacher-category','Pencil set'),deny('denied'));
  await category(a,'category','Pencil set');
  assert.equal((await category(a,'category','Pencil set')).replayed,true);
  await category(b,'rename-category','Colouring pencil set');
  assert.equal((await read(a)).categories.find(c=>c.id==='pencil_set').label,'Colouring pencil set');
  await mutation(a,'adminAddItem','add-pencils','PENCIL-01',{type:'pencil_set',slot:'P01',condition:'good'});
  assert.equal((await avail('2026-12-10',[1])).slots[0].remaining.pencil_set,1);
  assert.equal((await command('teacher-a',{action:'day',date:'2026-12-10'})).categories.find(c=>c.id==='pencil_set').label,'Colouring pencil set');
  await assert.rejects(command('teacher-a',{action:'reserve',operationId:'unknown-category',date:'2026-12-10',periods:[1],classId:'class-teacher-a',quantities:{unknown:1}}),deny('capacity'));
  const supplies=(await command('teacher-a',{action:'reserve',operationId:'supplies',date:'2026-12-10',
    periods:[1],classId:'class-teacher-a',quantities:{pencil_set:1}})).booking;
  const itemCommand=(action,operationId,extra={})=>command('teacher-a',{action,operationId,
    bookingId:supplies.id,deviceId:'PENCIL-01',...extra});
  await assert.rejects(mutation(a,'adminSetUnavailable','block-pencils','PENCIL-01',{status:'maintenance'}),deny('capacity'));
  await itemCommand('pickup','collect-pencils');
  assert.equal((await avail('2026-12-10',[2])).slots[0].remaining.pencil_set,0);
  await itemCommand('return','return-pencils',{condition:'good'});
  assert.equal((await avail('2026-12-10',[2])).slots[0].remaining.pencil_set,1);
  const supplyBooking=(await root.collection('equipmentPilotBookings').doc(supplies.id).get()).data();
  assert.equal(supplyBooking.status,'completed');
  // Mixed-category batch: preserve each device's own pickup/return trail,
  // including a request containing an already-held ID. Existing scalar
  // history remains visible and foreign administrators remain denied.
  const mixedBatch=(await command('teacher-a',{action:'reserve',operationId:'mixed-batch-history',
    date:'2026-12-10',periods:[2],quantities:{ipad:1,laptop:1}})).booking;
  // The existing run is fixed to P1; use a separate isolated clock in P2.
  const p2Run=isolatedEquipmentPilot(app,()=>new Date('2026-12-10T09:15:00Z'));
  const p2=(body)=>p2Run(users['teacher-a'],{schoolKey,bookingId:mixedBatch.id,...body});
  const ready=await command('teacher-a',{action:'day',date:'2026-12-10'});
  assert.equal(ready.suggestedDeviceTypes['IPAD-01'],'ipad');
  assert.equal(ready.suggestedDeviceTypes['LAPTOP-01'],'laptop');
  assert.equal(ready.suggestedDeviceTypes['PENCIL-01'],'pencil_set');
  await p2({action:'pickup',operationId:'batch-history-first',deviceIds:['IPAD-01']});
  const batchCommand={action:'pickup',operationId:'batch-history-second',deviceIds:['IPAD-01','LAPTOP-01']};
  await p2(batchCommand);
  assert.equal((await p2(batchCommand)).replayed,true);
  const ipadHeld=await history(b,'IPAD-01');
  const laptopHeld=await history(b,'LAPTOP-01');
  assert.equal(ipadHeld.events.filter(e=>e.action==='pickup'&&e.periods.includes(2)).length,1);
  assert.equal(laptopHeld.events.filter(e=>e.action==='pickup'&&e.periods.includes(2)).length,1);
  assert.ok(!JSON.stringify(laptopHeld).includes('studentId'));
  await assert.rejects(history('equipment-admin-outside','LAPTOP-01'),deny('denied'));
  await assert.rejects(mutation(a,'adminRemoveItem','batch-held-retire','LAPTOP-01'),deny('conflict'));
  await p2({action:'return',operationId:'batch-history-return-ipad',deviceId:'IPAD-01',condition:'good'});
  await p2({action:'return',operationId:'batch-history-return-laptop',deviceId:'LAPTOP-01',condition:'good'});
  const retired=await mutation(a,'adminRemoveItem','retire-used-laptop','LAPTOP-01');
  assert.equal(retired.inventory.find(i=>i.id==='LAPTOP-01').status,'retired');
  assert.equal((await mutation(a,'adminRemoveItem','retire-used-laptop','LAPTOP-01')).replayed,true);
  const retiredHistory=await history(b,'LAPTOP-01');
  assert.equal(retiredHistory.currentCustody,null);
  assert.equal(retiredHistory.events.filter(e=>e.action==='pickup').length,1);
  assert.equal(retiredHistory.events.filter(e=>e.action==='return').length,1);
  assert.equal(retiredHistory.events.filter(e=>e.action==='adminRemoveItem'&&e.status==='retired').length,1);
  const afterRetire=await command('teacher-a',{action:'day',date:'2026-12-10'});
  assert.ok(!afterRetire.suggestedDeviceIds.includes('LAPTOP-01'));
  assert.ok(!Object.hasOwn(afterRetire.suggestedDeviceTypes,'LAPTOP-01'));
  console.log('PASS batch custody history, replay, retirement history and typed suggestions');
  await root.collection('equipmentPilotAdminGrants').doc(a).update({active:false});
  await assert.rejects(read(a),deny('denied'));
  await assert.rejects(history(a),deny('denied'));
  await assert.rejects(overview(a),deny('denied'));
  await assert.rejects(repair(a,'repair'),deny('denied'));
  const url='http://127.0.0.1:18186/v1/projects/'+PILOT_PROJECT+'/databases/(default)/documents/schools/'+schoolKey+'/equipmentPilot/config';
  const direct=await fetch(url,{method:'PATCH',headers:{Authorization:'Bearer '+users[b],'Content-Type':'application/json'},
    body:JSON.stringify({fields:{tamper:{booleanValue:true}}})});
  assert.equal(direct.status,403);
  console.log('PASS administrator inventory: distinct grants, denial/revocation, concurrent slot uniqueness, future reservation/custody protection, verified repair and audit replay');
}
