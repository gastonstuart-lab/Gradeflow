import {DocumentData, DocumentReference, FieldValue, Timestamp, Transaction} from "firebase-admin/firestore";
import {EquipmentReservationError, EquipmentSlotState, validResourceType} from "./equipment_reservations";

export type CustodyCommand = {
  action: "pickup" | "assign" | "return";
  schoolKey: string;
  operationId: string;
  bookingId: string;
  deviceId: string;
  studentId?: string;
  condition?: string;
};

type Entry = {deviceId:string;type:string;state:"collected"|"assigned"|"returned";
  studentId?:string;segment:number;dueAt:Timestamp;condition?:string;assignedSlot?:string;
  placementVerified?:boolean;history?:Entry[]};
type Dependencies = {
  tx: Transaction; root: DocumentReference; configRef: DocumentReference;
  config: DocumentData; bookingRef: DocumentReference; booking: DocumentData | undefined;
  receipt: DocumentReference; digest: string; uid: string; command: CustodyCommand; now:Date;
};

function reject(message: string): never {
  throw new EquipmentReservationError("conflict", message);
}

export function schoolClock(config:DocumentData,now:Date) {
  if(typeof config.timeZone!=="string") reject("School custody time zone is required.");
  let parts:Intl.DateTimeFormatPart[];
  try { parts=new Intl.DateTimeFormat("en-CA",{timeZone:config.timeZone,year:"numeric",month:"2-digit",
    day:"2-digit",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"}).formatToParts(now); }
  catch { return reject("Invalid school time zone."); }
  const part=(key:string)=>parts.find(p=>p.type===key)!.value;
  return {day:`${part("year")}-${part("month")}-${part("day")}`,
    minute:Number(part("hour"))*60+Number(part("minute")),second:Number(part("second"))};
}

/** Do not double-count holds already included in their reservation ledger. */
export function withPhysicalHolds(state:EquipmentSlotState,holds:DocumentData[]):EquipmentSlotState {
  const capacity={...state.capacity};
  for(const hold of holds) {
    if(!validResourceType(hold.type)||!Object.hasOwn(capacity,hold.type)||typeof hold.bookingId!=="string") reject("Custody integrity failure.");
    if(state.bookings[hold.bookingId]?.status!=="reserved") {
      const type=hold.type;
      capacity[type]=Math.max(0,capacity[type]-1);
    }
  }
  return {...state,capacity};
}

function complete(booking:DocumentData,items:Entry[]):boolean {
  const starts=(booking.periods as number[]).filter((p,i,all)=>i===0||p!==all[i-1]+1);
  const episodes=items.flatMap(i=>[i,...i.history??[]]);
  return starts.every(segment=>Object.entries(booking.quantities as Record<string,number>).every(([type,n])=>
    episodes.filter(i=>i.segment===segment&&i.type===type&&i.state==="returned").length>=n));
}

/** Runs inside the same authenticated school-grant transaction as reservations. */
export async function changeCustody(d: Dependencies): Promise<DocumentData> {
  const {tx,root,config,booking,command:c,uid,now} = d;
  if (!booking || booking.teacherId !== uid || booking.id !== c.bookingId) {
    throw new EquipmentReservationError("denied", "Booking is not yours.");
  }
  if (typeof booking.classId === "string" && booking.classId.length > 0 && booking.classId !== "no-class") {
    const clsRef = root.firestore.collection("users").doc(uid).collection("classes").doc(booking.classId);
    const cls = (await tx.get(clsRef)).data();
    if (!cls || cls.teacherId !== uid || cls.classId !== booking.classId)
      throw new EquipmentReservationError("denied", "Current class ownership is required.");
    if (c.action !== "return" && (cls.isArchived === true || cls.isDeleted === true))
      throw new EquipmentReservationError("denied", "An active class is required.");
  }
  const asset = config.inventory.find((i:DocumentData) => i.id === c.deviceId);
  if (!asset) reject("Unknown device.");
  if (typeof asset.slot === "string" &&
      config.inventory.some((i:DocumentData) => i.id !== asset.id && i.slot === asset.slot)) {
    reject("Charging slots must be unique.");
  }
  const activeRef = root.collection("equipmentPilotCustody").doc(c.deviceId);
  const active = (await tx.get(activeRef)).data();
  const items: Entry[] = [...(booking.items ?? [])];
  const index = items.findIndex(item => item.deviceId === c.deviceId),prior=items[index];
  const clock=schoolClock(config,now);
  let changed=true;
  if (c.action === "pickup") {
    if(!["reserved","collected"].includes(booking.status)) reject("This booking is closed.");
    if(active?.bookingId===booking.id&&active?.teacherId===uid&&prior&&prior.state!=="returned") changed=false;
    else {
    if (active || asset.status !== "ready") reject("Device is unavailable.");
    const ps=booking.periods as number[],slots=ps.map(p=>config.periods?.find((s:DocumentData)=>s.period===p));
    const current=slots.findIndex(s=>s&&clock.minute>=s.start&&clock.minute<s.end);
    if(clock.day!==booking.date||current<0||config.closedDates?.includes(booking.date)||
        booking.date<config.bookingStart||booking.date>config.bookingEnd)
      throw new EquipmentReservationError("denied","Pick up during a reserved open school period.");
    let start=current,end=current;
    while(start>0&&ps[start]===ps[start-1]+1) start--;
    while(end+1<ps.length&&ps[end+1]===ps[end]+1) end++;
    const segment=ps[start];
    if(prior&&prior.segment===segment) reject("This device was already returned for this period group.");
    if (!validResourceType(asset.type)||!Object.hasOwn(booking.quantities,asset.type)||
        items.filter(i => i.segment===segment && i.type === asset.type).length >= booking.quantities[asset.type]) {
      reject("The confirmed quantity has already been collected.");
    }
    const dueAt=Timestamp.fromMillis(now.getTime()+((slots[end].end-clock.minute)*60-clock.second)*1000);
    const entry:Entry={deviceId:c.deviceId,type:asset.type,state:"collected",segment,dueAt,
      ...(typeof asset.slot==="string"?{assignedSlot:asset.slot}:{}),
      history:prior?[...prior.history??[],{...prior,history:[]}]:[]};
    if(index<0) items.push(entry); else items[index]=entry;
    tx.create(activeRef,{bookingId:booking.id,teacherId:uid,type:asset.type,dueAt,at:FieldValue.serverTimestamp()});
    }
  } else if(c.action==="return"&&prior?.state==="returned"&&!active&&c.condition===prior.condition) changed=false;
  else {
    if (active?.bookingId !== booking.id || active?.teacherId !== uid || index < 0 ||
        items[index].state === "returned") reject("Device is outside your custody.");
    if (c.action === "assign") {
      const periodClassId = booking.periodClasses?.[String(prior.segment)] ?? booking.classId;
      if (typeof periodClassId !== "string" || !periodClassId) {
        throw new EquipmentReservationError("denied", "This booking has no class assigned for pupil checkout.");
      }
      const assignClsRef = root.firestore.collection("users").doc(uid).collection("classes").doc(periodClassId);
      const assignCls = (await tx.get(assignClsRef)).data();
      if (!assignCls || assignCls.teacherId !== uid || assignCls.classId !== periodClassId ||
          assignCls.isArchived === true || assignCls.isDeleted === true) {
        throw new EquipmentReservationError("denied", "An active class is required.");
      }
      const student = await tx.get(assignClsRef.collection("students").doc(c.studentId!));
      if (student.data()?.classId !== periodClassId || student.data()?.studentId!==c.studentId ||
          student.data()?.isArchived===true || student.data()?.isDeleted===true) {
        throw new EquipmentReservationError("denied","Student is outside this class.");
      }
      changed=prior.studentId!==c.studentId;
      items[index] = {...prior,state:"assigned",studentId:c.studentId};
    } else {
      if (!["good","damaged","locked"].includes(c.condition!)) reject("Choose a return condition; missing devices cannot be returned.");
      items[index] = {...prior,state:"returned",condition:c.condition,
        ...(typeof asset.slot==="string"?{assignedSlot:asset.slot}:{}),
        placementVerified:false};
      tx.delete(activeRef);
      if (c.condition !== "good") {
        tx.update(d.configRef,{inventory:config.inventory.map((i:DocumentData) =>
          i.id === c.deviceId ? {...i,status:"quarantined"} : i)});
      }
    }
  }
  const updated = {...booking,items,status:complete(booking,items)?"completed":"collected"};
  if(changed) {
    // Reservations read this config too: fence physical changes against a
    // concurrent availability/reservation query, including an empty hold set.
    if(c.action==="pickup"||c.action==="return")
      tx.update(d.configRef,{custodyRevision:FieldValue.increment(1)});
    // Firestore transforms cannot be nested inside an array. Keep commit times
    // in a device-keyed map, with append-only operation events for every episode.
    const custodyTimes={...booking.custodyTimes};
    custodyTimes[c.deviceId]={...custodyTimes[c.deviceId],
      ...(c.action==="pickup"?{collectedAt:FieldValue.serverTimestamp()}:{}),
      ...(c.action==="return"?{returnedAt:FieldValue.serverTimestamp()}:{}),
    };
    tx.set(d.bookingRef,{...updated,custodyTimes});
    tx.create(root.collection("equipmentPilotEvents").doc(d.receipt.id),{...c,teacherId:uid,
      ...(c.action==="return"?{
        ...(typeof asset.slot==="string"?{assignedSlot:asset.slot}:{}),
        placementVerified:false,
        overdue:prior.dueAt.toMillis()<now.getTime()}:{}),at:FieldValue.serverTimestamp()});
  }
  tx.create(d.receipt,{teacherId:uid,digest:d.digest,bookingId:booking.id,action:c.action,
    deviceId:c.deviceId,
    ...(c.action==="return"?{condition:c.condition,
      ...(typeof asset.slot==="string"?{assignedSlot:asset.slot}:{}),
      placementVerified:false}:{}),
    changed,at:FieldValue.serverTimestamp()});
  return updated;
}
