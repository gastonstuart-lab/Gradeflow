/** Read-only administrator hardware history. Do not return student identities or rosters. */
import {DocumentData, DocumentReference, Transaction} from "firebase-admin/firestore";
import {EquipmentReservationError, equipmentSlotKey} from "./equipment_reservations";

type Lesson = {teacherId:string;classId:string;date:string;periods:number[]};
type Hold = Lesson & {collectedAt:string;dueAt:string;overdue:boolean};
type HistoryEvent = {
  action:string;actorId:string;actorRole:"teacher"|"admin";at:string;
  classId?:string;date?:string;periods?:number[];condition?:string;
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
  return {teacherId,classId:identifier(booking.classId),date:booking.date,periods:booking.periods};
}
const historyLimit=25;

/** Called inside the same school-membership/admin-grant transaction as inventory reads. */
export async function readAdminItemHistory(tx:Transaction,root:DocumentReference,deviceId:string,
  hold:DocumentData|undefined,now:Date):Promise<AdminItemHistory> {
  const query=(name:string)=>root.collection(name).where("deviceId","==",deviceId)
    .orderBy("at","desc").limit(historyLimit+1);
  const [teacherEvents,adminEvents]=await Promise.all([
    tx.get(query("equipmentPilotEvents")),tx.get(query("equipmentPilotAdminEvents")),
  ]);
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
  for(const doc of teacherEvents.docs) {
    const event=doc.data();
    if(event.deviceId!==deviceId||event.schoolKey!==root.id||
       !["pickup","assign","return"].includes(event.action)) conflict("Invalid custody history.");
    const actorId=identifier(event.teacherId),bookingId=identifier(event.bookingId);
    const details=lesson(await getBooking(bookingId),bookingId,actorId,root.id);
    events.push({action:event.action,actorRole:"teacher",actorId,at:timestamp(event.at),
      classId:details.classId,date:details.date,periods:details.periods,
      ...(event.action==="return"
        ? {
            ...(["good","damaged","locked"].includes(event.condition) ? {condition:event.condition} : {}),
            placementVerified:event.placementVerified===true,
          }
        : {})});
  }
  for(const doc of adminEvents.docs) {
    const event=doc.data();
    if(event.deviceId!==deviceId||!["adminAddItem","adminSetUnavailable","adminRepair"].includes(event.action)||
      typeof event.reason!=="string"||event.reason.length>300||
      !["ready","maintenance","quarantined"].includes(event.after?.status))
      conflict("Invalid administrator history.");
    events.push({action:event.action,actorRole:"admin",actorId:identifier(event.adminId),
      at:timestamp(event.at),reason:event.reason,status:event.after.status});
  }
  events.sort((a,b)=>b.at.localeCompare(a.at)||a.action.localeCompare(b.action));
  return {deviceId,currentCustody,events:events.slice(0,historyLimit),truncated:events.length>historyLimit};
}
