/** Read-only administrator hardware history. Do not return student identities or rosters. */
import {DocumentData, DocumentReference, Transaction} from "firebase-admin/firestore";
import {resolveBookingClassName, resolveStaffDisplayNames} from "./equipment_pilot_admin_overview";
import {EquipmentReservationError, equipmentSlotKey} from "./equipment_reservations";

type Lesson = {teacherId:string;classId:string;className?:string;date:string;periods:number[]};
type Hold = Lesson & {teacherName?:string;collectedAt:string;dueAt:string;overdue:boolean};
type HistoryEvent = {
  action:string;actorId:string;actorName?:string;actorRole:"teacher"|"admin";at:string;
  classId?:string;className?:string;date?:string;periods?:number[];condition?:string;
  placementVerified?:boolean;reason?:string;status?:string;
};
export type AdminItemHistory = {
  deviceId:string;currentCustody:Hold|null;events:HistoryEvent[];truncated:boolean;
};

function conflict(message:string):never {
  throw new EquipmentReservationError("conflict",message);
}
function identifier(value:unknown):string {
  if(typeof value!=="string"||!/^[A-Za-z0-9_-]{1,100}$/.test(value)||
    ["constructor","prototype","__proto__"].includes(value)) conflict("Invalid history identifier.");
  return value;
}
function timestamp(value:unknown):string {
  if(!value||typeof (value as {toDate?:unknown}).toDate!=="function")
    conflict("History timestamp unavailable.");
  const date=(value as {toDate:()=>Date}).toDate();
  if(!(date instanceof Date)||!Number.isFinite(date.getTime())) conflict("Invalid history timestamp.");
  return date.toISOString();
}
function lesson(booking:DocumentData|undefined,bookingId:string,teacherId:string,schoolId:string):Lesson {
  if(!booking||booking.id!==bookingId||booking.teacherId!==teacherId||
    typeof booking.date!=="string"||!Array.isArray(booking.periods)||booking.periods.length<1||
    booking.periods.length>8||new Set(booking.periods).size!==booking.periods.length)
    conflict("Custody booking history unavailable.");
  for(const period of booking.periods) equipmentSlotKey({schoolId,date:booking.date,period});
  const className=resolveBookingClassName(booking);
  return {teacherId,classId:identifier(booking.classId),
    ...(className?{className}:{}),date:booking.date,periods:booking.periods};
}
const historyLimit=25;

/** Called inside the same school-membership/admin-grant transaction as inventory reads. */
export async function readAdminItemHistory(tx:Transaction,root:DocumentReference,deviceId:string,
  hold:DocumentData|undefined,now:Date):Promise<AdminItemHistory> {
  const query=(name:string)=>root.collection(name).where("deviceId","==",deviceId)
    .orderBy("at","desc").limit(historyLimit+1);
  // A batch pickup has one event shared by its newly collected devices.
  // Read both legacy scalar and batch shapes without duplicating an event.
  const [scalarEvents,batchEvents,adminEvents]=await Promise.all([
    tx.get(query("equipmentPilotEvents")),
    tx.get(root.collection("equipmentPilotEvents").where("deviceIds","array-contains",deviceId)
      .orderBy("at","desc").limit(historyLimit+1)),
    tx.get(query("equipmentPilotAdminEvents")),
  ]);
  const teacherEvents=new Map([...scalarEvents.docs,...batchEvents.docs].map(d=>[d.id,d]));
  const bookingCache=new Map<string,Promise<DocumentData|undefined>>();
  const getBooking=(bookingId:string)=>{
    let pending=bookingCache.get(bookingId);
    if(!pending) {
      pending=tx.get(root.collection("equipmentPilotBookings").doc(bookingId)).then(s=>s.data());
      bookingCache.set(bookingId,pending);
    }
    return pending;
  };
  let currentCustody:Hold|null=null;
  if(hold) {
    const teacherId=identifier(hold.teacherId),bookingId=identifier(hold.bookingId);
    const data=await getBooking(bookingId);
    const details=lesson(data,bookingId,teacherId,root.id);
    if(!Array.isArray(data?.items)||!data.items.some((i:DocumentData)=>
      i.deviceId===deviceId&&["collected","assigned"].includes(i.state)))
      conflict("Current custody does not match its booking.");
    const dueAt=timestamp(hold.dueAt);
    currentCustody={...details,collectedAt:timestamp(hold.at),dueAt,overdue:Date.parse(dueAt)<now.getTime()};
  }
  const events:HistoryEvent[]=[];
  for(const doc of teacherEvents.values()) {
    const event=doc.data();
    if(event.schoolKey!==root.id||!["pickup","assign","return"].includes(event.action))
      conflict("Invalid custody history.");
    if(Array.isArray(event.deviceIds)) {
      if(event.action!=="pickup") conflict("Invalid batch custody history.");
      for(const id of event.deviceIds) identifier(id);
      // Older callers could supply both fields; pickup used the array, not the scalar.
      if(!event.deviceIds.includes(deviceId)) continue;
    } else if(event.deviceId!==deviceId) conflict("Invalid custody history.");
    const actorId=identifier(event.teacherId),bookingId=identifier(event.bookingId);
    const details=lesson(await getBooking(bookingId),bookingId,actorId,root.id);
    events.push({action:event.action,actorRole:"teacher",actorId,at:timestamp(event.at),
      classId:details.classId,
      ...(details.className?{className:details.className}:{}),
      date:details.date,periods:details.periods,
      ...(event.action==="return"
        ? {
            ...(["good","damaged","locked"].includes(event.condition) ? {condition:event.condition} : {}),
            placementVerified:event.placementVerified===true,
          }
        : {})});
  }
  for(const doc of adminEvents.docs) {
    const event=doc.data();
    const removed=event.action==="adminRemoveItem";
    const status=event.after?.status;
    const validStatus=removed
      ? event.after===null||status==="retired"
      : ["ready","maintenance","quarantined"].includes(status);
    if(event.deviceId!==deviceId||
      !["adminAddItem","adminSetUnavailable","adminRepair","adminRemoveItem"].includes(event.action)||
      typeof event.reason!=="string"||event.reason.length>300||!validStatus)
      conflict("Invalid administrator history.");
    events.push({action:event.action,actorRole:"admin",actorId:identifier(event.adminId),
      at:timestamp(event.at),reason:event.reason,...(status?{status}:{})});
  }
  const staffNames=await resolveStaffDisplayNames(tx,root,[
    ...(currentCustody?[currentCustody.teacherId]:[]),
    ...events.map(e=>e.actorId),
  ]);
  if(currentCustody) {
    const teacherName=staffNames.get(currentCustody.teacherId);
    if(teacherName) currentCustody.teacherName=teacherName;
  }
  for(const e of events) {
    const actorName=staffNames.get(e.actorId);
    if(actorName) e.actorName=actorName;
  }
  events.sort((a,b)=>b.at.localeCompare(a.at)||a.action.localeCompare(b.action));
  return {deviceId,currentCustody,events:events.slice(0,historyLimit),truncated:events.length>historyLimit};
}
