/** Read-only school equipment overview, scoped to the already-authorized administrator transaction. */
import {DocumentData, DocumentReference, Transaction} from "firebase-admin/firestore";
import {categoriesFor, ResourceCategory} from "./equipment_pilot_catalog";
import {schoolClock, withPhysicalHolds} from "./equipment_pilot_custody";
import {EquipmentQuantities, EquipmentReservationError, EquipmentSlotState,
  equipmentSlotKey, remainingEquipment, PILOT_MAX_ITEMS} from "./equipment_reservations";

type SummaryBooking={id:string;teacherId:string;classId?:string;periods:number[];
  status:string;quantities:EquipmentQuantities};
type Outstanding={deviceId:string;teacherId:string;classId?:string;date:string;dueAt:string;overdue:boolean};
export type AdminDayOverview={date:string;schoolToday:string;timeZone:string;
  categories:ResourceCategory[];slots:{period:number;remaining:EquipmentQuantities}[];
  bookings:SummaryBooking[];outstanding:Outstanding[];bookingOpen:boolean};

function invalid(message:string):never {throw new EquipmentReservationError("conflict",message);}
function identifier(value:unknown):string {
  if(typeof value!=="string"||!/^[A-Za-z0-9_-]{1,100}$/.test(value)||
    ["constructor","prototype","__proto__"].includes(value)) invalid("Invalid equipment overview identity.");
  return value;
}
function booking(data:DocumentData|undefined,key:string,school:string,capacity:EquipmentQuantities):SummaryBooking {
  if(!data||data.id!==key||typeof data.date!=="string"||!Array.isArray(data.periods)||
    data.periods.length<1||data.periods.length>8||new Set(data.periods).size!==data.periods.length||
    !["reserved","collected","completed","cancelled"].includes(data.status))
    invalid("Booking overview integrity failure.");
  for(const period of data.periods) equipmentSlotKey({schoolId:school,date:data.date,period});
  const q=data.quantities;
  if(!q||typeof q!=="object"||Array.isArray(q)||
    Object.entries(q).some(([k,n])=>!Object.hasOwn(capacity,k)||
      typeof n!=="number"||!Number.isSafeInteger(n)||n<0||n>PILOT_MAX_ITEMS))
    invalid("Invalid booking quantity.");
  return {id:key,teacherId:identifier(data.teacherId),
    ...(typeof data.classId==="string"&&data.classId?{classId:identifier(data.classId)}:{}),
    periods:[...data.periods].sort((a,b)=>a-b),status:data.status,quantities:{...q}};
}

export async function readAdminDayOverview(tx:Transaction,root:DocumentReference,config:DocumentData,
  capacity:EquipmentQuantities,held:{id:string;data:DocumentData}[],date:string,now:Date):Promise<AdminDayOverview> {
  const schoolId=root.id;
  equipmentSlotKey({schoolId,date,period:1});
  const [daily,...ledgers]=await Promise.all([
    tx.get(root.collection("equipmentPilotBookings").where("date","==",date).limit(201)),
    ...Array.from({length:8},(_,i)=>tx.get(root.collection("equipmentPilotSlots").doc(date+"-p"+(i+1)))),
  ]);
  if(daily.size>200) invalid("Daily overview exceeds pilot limit.");
  const records=new Map(daily.docs.map(d=>[d.id,d.data()]));
  const bookings=daily.docs.map(d=>{
    const data=d.data();
    if(data.date!==date) invalid("Booking date mismatch.");
    return booking(data,d.id,schoolId,capacity);
  }).sort((a,b)=>a.periods[0]-b.periods[0]||a.teacherId.localeCompare(b.teacherId)||a.id.localeCompare(b.id));
  const slots=ledgers.map((snap,i)=>{
    const period=i+1,slot={schoolId,date,period},data=snap.data();
    if(data&&(data.schemaVersion!==1||data.slot?.schoolId!==schoolId||data.slot?.date!==date||
      data.slot?.period!==period||!data.bookings||typeof data.bookings!=="object"||
      Array.isArray(data.bookings)||Object.keys(data.bookings).length>200))
      invalid("Slot ledger integrity failure.");
    const state:EquipmentSlotState={slot,capacity,bookings:data?.bookings??{}};
    return {period,remaining:remainingEquipment(withPhysicalHolds(state,held.map(h=>h.data)))};
  });
  const outstanding:Outstanding[]=[];
  for(const hold of held) {
    const deviceId=identifier(hold.id),key=identifier(hold.data.bookingId);
    if(!config.inventory.some((i:DocumentData)=>i.id===deviceId&&i.type===hold.data.type))
      invalid("Unknown hardware in custody.");
    if(!records.has(key)) {
      const record=(await tx.get(root.collection("equipmentPilotBookings").doc(key))).data();
      if(!record) invalid("Custody booking unavailable.");
      records.set(key,record);
    }
    const record=records.get(key)!;
    const b=booking(record,key,schoolId,capacity);
    if(b.teacherId!==hold.data.teacherId||!Array.isArray(record.items)||
      !record.items.some((i:DocumentData)=>i.deviceId===deviceId&&["collected","assigned"].includes(i.state))||
      typeof hold.data.dueAt?.toDate!=="function") invalid("Custody overview integrity failure.");
    const due=hold.data.dueAt.toDate();
    if(!(due instanceof Date)||!Number.isFinite(due.getTime())) invalid("Invalid custody due time.");
    outstanding.push({deviceId,teacherId:b.teacherId,
      ...(b.classId?{classId:b.classId}:{}),
      date:record.date,
      dueAt:due.toISOString(),overdue:due.getTime()<now.getTime()});
  }
  outstanding.sort((a,b)=>a.dueAt.localeCompare(b.dueAt)||a.deviceId.localeCompare(b.deviceId));
  if(typeof config.bookingStart!=="string"||typeof config.bookingEnd!=="string"||
      !Array.isArray(config.closedDates)) invalid("Invalid booking calendar.");
  const clock=schoolClock(config,now);
  return {date,schoolToday:clock.day,timeZone:config.timeZone,categories:categoriesFor(config),
    slots,bookings,outstanding,bookingOpen:date>=config.bookingStart&&date<=config.bookingEnd&&!config.closedDates.includes(date)};
}
