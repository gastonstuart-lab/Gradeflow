import {DocumentData, DocumentReference, FieldValue, Transaction} from "firebase-admin/firestore";
import {EquipmentReservationError} from "./equipment_reservations";

export type CustodyCommand = {
  action: "pickup" | "assign" | "return";
  schoolKey: string;
  operationId: string;
  bookingId: string;
  deviceId: string;
  studentId?: string;
  slot?: string;
  condition?: string;
};

type Entry = {deviceId: string; type: "ipad" | "laptop"; state: "collected" | "assigned" | "returned"; studentId?: string};
type Dependencies = {
  tx: Transaction; root: DocumentReference; configRef: DocumentReference;
  config: DocumentData; bookingRef: DocumentReference; booking: DocumentData | undefined;
  receipt: DocumentReference; digest: string; uid: string; command: CustodyCommand;
};

function reject(message: string): never {
  throw new EquipmentReservationError("conflict", message);
}

/** Runs inside the same authenticated school-grant transaction as reservations. */
export async function changeCustody(d: Dependencies): Promise<DocumentData> {
  const {tx,root,config,booking,command:c,uid} = d;
  if (!booking || booking.teacherId !== uid || booking.id !== c.bookingId) {
    throw new EquipmentReservationError("denied", "Booking is not yours.");
  }
  if (!["reserved","collected"].includes(booking.status)) reject("This booking is closed.");
  const asset = config.inventory.find((i:DocumentData) => i.id === c.deviceId);
  if (!asset || typeof asset.slot !== "string") reject("Unknown device or charging slot.");
  const activeRef = root.collection("equipmentPilotCustody").doc(c.deviceId);
  const active = (await tx.get(activeRef)).data();
  const items: Entry[] = [...(booking.items ?? [])];
  let index = items.findIndex(item => item.deviceId === c.deviceId);
  let status = "collected";
  if (c.action === "pickup") {
    if (active || index >= 0 || asset.status !== "ready") reject("Device is unavailable.");
    if (items.filter(i => i.type === asset.type).length >= booking.quantities[asset.type]) {
      reject("The confirmed quantity has already been collected.");
    }
    items.push({deviceId:c.deviceId,type:asset.type,state:"collected"});
    tx.create(activeRef,{bookingId:booking.id,teacherId:uid});
  } else {
    if (active?.bookingId !== booking.id || active?.teacherId !== uid || index < 0 ||
        items[index].state === "returned") reject("Device is outside your custody.");
    if (c.action === "assign") {
      const student = await tx.get(root.collection("equipmentPilotRoster").doc(c.studentId!));
      if (student.data()?.classId !== booking.classId) {
        throw new EquipmentReservationError("denied","Student is outside this class.");
      }
      items[index] = {...items[index],state:"assigned",studentId:c.studentId};
    } else {
      if (c.slot !== asset.slot) reject("Charging slot does not match this device.");
      if (c.condition !== "good" && c.condition !== "damaged") reject("Choose a return condition.");
      items[index] = {...items[index],state:"returned"};
      tx.delete(activeRef);
      if (c.condition === "damaged") {
        tx.update(d.configRef,{inventory:config.inventory.map((i:DocumentData) =>
          i.id === c.deviceId ? {...i,status:"quarantined"} : i)});
      }
      if (items.every(i => i.state === "returned") &&
          items.length === booking.quantities.ipad + booking.quantities.laptop) status = "completed";
    }
  }
  const updated = {...booking,items,status};
  tx.set(d.bookingRef,updated);
  tx.create(d.receipt,{teacherId:uid,digest:d.digest,bookingId:booking.id,action:c.action});
  tx.create(root.collection("equipmentPilotEvents").doc(d.receipt.id),
    {...c,teacherId:uid,at:FieldValue.serverTimestamp()});
  return updated;
}
