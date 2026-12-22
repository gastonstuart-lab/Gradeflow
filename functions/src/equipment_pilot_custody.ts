import {DocumentData, DocumentReference, FieldValue, Timestamp, Transaction} from "firebase-admin/firestore";
import {EquipmentReservationError, EquipmentSlotState, validResourceType} from "./equipment_reservations";

export type CustodyCommand = {
  action: "pickup" | "assign" | "return";
  schoolKey: string;
  operationId: string;
  bookingId: string;
  deviceId?: string;
  deviceIds?: string[];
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
  remainingForPeriod?: (day: string, period: number) => Promise<Record<string, number>>;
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

function formatMinute(minute: number): string {
  const clamped = Math.max(0, Math.min(1440, minute));
  const h = String(Math.floor(clamped / 60)).padStart(2, "0");
  const m = String(clamped % 60).padStart(2, "0");
  return `${h}:${m}`;
}

function pickupWindowMessage(
  ps: number[],
  slots: (DocumentData | undefined)[],
  clock: { day: string; minute: number },
  bookingDate: string,
): string {
  const windows = ps
    .map((p, i) => {
      const s = slots[i];
      if (!s || !Number.isInteger(s.start) || !Number.isInteger(s.end)) {
        return `P${p}`;
      }
      return `P${p} (${formatMinute(s.start)}–${formatMinute(s.end)})`;
    })
    .join(", ");
  return `Pick up during a reserved open school period. Reserved window: ${windows} on ${bookingDate}. Current school time: ${formatMinute(clock.minute)} on ${clock.day}.`;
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
  const inventory = (config.inventory ?? []) as DocumentData[];
  const items: Entry[] = [...(booking.items ?? [])];
  const clock = schoolClock(config, now);
  let changed = true;
  const collectedIds: string[] = [];
  let singleAsset: DocumentData | undefined;
  let singlePrior: Entry | undefined;

  if (c.action === "pickup") {
    if (!["reserved", "collected"].includes(booking.status)) reject("This booking is closed.");
    const requestedIds = Array.isArray(c.deviceIds) && c.deviceIds.length > 0
      ? [...new Set(c.deviceIds)]
      : (c.deviceId ? [c.deviceId] : []);
    if (requestedIds.length === 0) reject("At least one device ID is required.");
    const activeSnaps = await Promise.all(
      requestedIds.map(id => tx.get(root.collection("equipmentPilotCustody").doc(id))),
    );
    const pendingWrites: { id: string; entry: Entry; type: string; dueAt: Timestamp }[] = [];
    const addedCounts: Record<string, number> = {};
    const ps = booking.periods as number[];
    const slots = ps.map(p => config.periods?.find((s: DocumentData) => s.period === p));
    const current = slots.findIndex(s => s && clock.minute >= s.start && clock.minute < s.end);
    let targetSegment: { start: number; end: number; prevPeriod: number | null } | undefined;
    if (current >= 0) {
      let start = current, end = current;
      while (start > 0 && ps[start] === ps[start - 1] + 1) start--;
      while (end + 1 < ps.length && ps[end + 1] === ps[end] + 1) end++;
      targetSegment = { start, end, prevPeriod: null };
    } else {
      for (let s = 0; s < ps.length; s++) {
        if (s > 0 && ps[s] === ps[s - 1] + 1) continue;
        const firstSlot = slots[s];
        const prevSlot = config.periods?.find((pCfg: DocumentData) => pCfg && pCfg.period === ps[s] - 1);
        if (
          prevSlot && Number.isInteger(prevSlot.start) && Number.isInteger(prevSlot.end) &&
          firstSlot && Number.isInteger(firstSlot.start) &&
          clock.minute >= prevSlot.start && clock.minute < firstSlot.start
        ) {
          let end = s;
          while (end + 1 < ps.length && ps[end + 1] === ps[end] + 1) end++;
          targetSegment = {
            start: s,
            end,
            prevPeriod: clock.minute < prevSlot.end ? (prevSlot.period as number) : null,
          };
          break;
        }
      }
    }
    for (let k = 0; k < requestedIds.length; k++) {
      const id = requestedIds[k];
      const asset = inventory.find(i => i.id === id);
      if (!asset) reject(`Unknown device (${id}).`);
      if (typeof asset.slot === "string" &&
          inventory.some((i: DocumentData) => i.id !== asset.id && i.slot === asset.slot)) {
        reject("Charging slots must be unique.");
      }
      const active = activeSnaps[k].data();
      const index = items.findIndex(item => item.deviceId === id);
      const prior = items[index];
      if (active?.bookingId === booking.id && active?.teacherId === uid && prior && prior.state !== "returned") {
        continue;
      }
      if (active || asset.status !== "ready") reject(`Device ${id} is unavailable.`);
      if (clock.day !== booking.date || !targetSegment || config.closedDates?.includes(booking.date) ||
          booking.date < config.bookingStart || booking.date > config.bookingEnd) {
        throw new EquipmentReservationError("denied", pickupWindowMessage(ps, slots, clock, booking.date));
      }
      const { start, end } = targetSegment;
      const segment = ps[start];
      if (prior && prior.segment === segment) reject(`Device ${id} was already returned for this period group.`);
      const alreadyType = items.filter(i => i.segment === segment && i.type === asset.type).length + (addedCounts[asset.type] ?? 0);
      if (!validResourceType(asset.type) || !Object.hasOwn(booking.quantities, asset.type) ||
          alreadyType >= booking.quantities[asset.type]) {
        reject(`The confirmed quantity has already been collected (check ${id}).`);
      }
      addedCounts[asset.type] = (addedCounts[asset.type] ?? 0) + 1;
      const dueAt = Timestamp.fromMillis(now.getTime() + ((slots[end].end - clock.minute) * 60 - clock.second) * 1000);
      const entry: Entry = {
        deviceId: id,
        type: asset.type,
        state: "collected",
        segment,
        dueAt,
        ...(typeof asset.slot === "string" ? { assignedSlot: asset.slot } : {}),
        history: prior ? [...prior.history ?? [], { ...prior, history: [] }] : [],
      };
      pendingWrites.push({ id, entry, type: asset.type, dueAt });
    }
    if (pendingWrites.length > 0 && targetSegment?.prevPeriod != null && d.remainingForPeriod) {
      const remaining = await d.remainingForPeriod(booking.date, targetSegment.prevPeriod);
      for (const [type, count] of Object.entries(addedCounts)) {
        if ((remaining[type] ?? 0) < count) {
          throw new EquipmentReservationError(
            "capacity",
            `Early pickup is unavailable because P${targetSegment.prevPeriod} has bookings or holds using these devices.`,
          );
        }
      }
    }
    if (pendingWrites.length === 0) {
      changed = false;
    } else {
      for (const w of pendingWrites) {
        const idx = items.findIndex(item => item.deviceId === w.id);
        if (idx < 0) items.push(w.entry); else items[idx] = w.entry;
        collectedIds.push(w.id);
        tx.create(root.collection("equipmentPilotCustody").doc(w.id), {
          bookingId: booking.id,
          teacherId: uid,
          type: w.type,
          dueAt: w.dueAt,
          at: FieldValue.serverTimestamp(),
        });
      }
    }
  } else {
    const deviceId = c.deviceId;
    if (!deviceId) reject("Unknown device.");
    const asset = inventory.find((i: DocumentData) => i.id === deviceId);
    if (!asset) reject("Unknown device.");
    if (typeof asset.slot === "string" &&
        inventory.some((i: DocumentData) => i.id !== asset.id && i.slot === asset.slot)) {
      reject("Charging slots must be unique.");
    }
    singleAsset = asset;
    const activeRef = root.collection("equipmentPilotCustody").doc(deviceId);
    const active = (await tx.get(activeRef)).data();
    const index = items.findIndex(item => item.deviceId === deviceId), prior = items[index];
    singlePrior = prior;
    if(c.action==="return"&&prior?.state==="returned"&&!active&&c.condition===prior.condition) changed=false;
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
        tx.update(d.configRef,{inventory:inventory.map((i:DocumentData) =>
          i.id === deviceId ? {...i,status:"quarantined"} : i)});
      }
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
    if (c.action === "pickup") {
      for (const id of collectedIds) {
        custodyTimes[id] = { ...custodyTimes[id], collectedAt: FieldValue.serverTimestamp() };
      }
    } else if (c.action === "return" && c.deviceId) {
      custodyTimes[c.deviceId] = { ...custodyTimes[c.deviceId], returnedAt: FieldValue.serverTimestamp() };
    } else if (c.deviceId) {
      custodyTimes[c.deviceId] = { ...custodyTimes[c.deviceId] };
    }
    tx.set(d.bookingRef,{...updated,custodyTimes});
    // The receipt retains the requested batch for idempotency. The event
    // records only newly collected hardware, not previously held devices
    // included in a later request (and never an ignored scalar ID).
    const eventCommand={...c};
    if(c.action==="pickup"&&c.deviceIds) {
      delete eventCommand.deviceId;
      eventCommand.deviceIds=collectedIds;
    }
    tx.create(root.collection("equipmentPilotEvents").doc(d.receipt.id),{...eventCommand,teacherId:uid,
      ...(c.action==="return"&&singleAsset&&singlePrior?{
        ...(typeof singleAsset.slot==="string"?{assignedSlot:singleAsset.slot}:{}),
        placementVerified:false,
        overdue:singlePrior.dueAt.toMillis()<now.getTime()}:{}),at:FieldValue.serverTimestamp()});
  }
  tx.create(d.receipt,{teacherId:uid,digest:d.digest,bookingId:booking.id,action:c.action,
    ...(c.deviceId?{deviceId:c.deviceId}:{}),
    ...(c.deviceIds?{deviceIds:c.deviceIds}:{}),
    ...(c.action==="return"&&singleAsset?{condition:c.condition,
      ...(typeof singleAsset.slot==="string"?{assignedSlot:singleAsset.slot}:{}),
      placementVerified:false}:{}),
    changed,at:FieldValue.serverTimestamp()});
  return updated;
}
