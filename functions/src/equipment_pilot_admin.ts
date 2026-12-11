/** Isolated administrator transactions. Never exported as a production callable. */
import {createHash} from "node:crypto";
import {Firestore, DocumentData, FieldValue} from "firebase-admin/firestore";
import {EquipmentQuantities, EquipmentReservationError, EquipmentSlotState, equipmentSlotKey} from "./equipment_reservations";
import {schoolClock, withPhysicalHolds} from "./equipment_pilot_custody";

type AssetType = "ipad" | "laptop";
type AssetStatus = "ready" | "maintenance" | "quarantined";
type Asset = {id:string; type:AssetType; status:AssetStatus; slot?:string};
type Change = {schoolKey:string; operationId:string; deviceId:string; reason:string};
export type AdminCommand = {action:"adminInventory";schoolKey:string}
  | (Change & {action:"adminAddItem";type:AssetType;slot:string;condition:"good"})
  | (Change & {action:"adminSetUnavailable";status:"maintenance"|"quarantined"})
  | (Change & {action:"adminRepair";slot:string;condition:"good"});
export type AdminResponse = {inventory:Asset[];heldDeviceIds:string[];replayed:boolean};

function fail(code:"invalid"|"denied"|"conflict"|"capacity", message:string):never {
  throw new EquipmentReservationError(code,message);
}
function ident(v:unknown):string {
  if(typeof v!=="string"||!/^[A-Za-z0-9_-]{1,100}$/.test(v)||
     ["__proto__","constructor","prototype"].includes(v)) fail("invalid","Invalid equipment identifier.");
  return v;
}
function reason(v:unknown):string {
  if(typeof v!=="string"||!v.trim()||v.length>300) fail("invalid","Enter a reason of 1–300 characters.");
  return v.trim();
}
function keys(x:Record<string,unknown>, allowed:string[]) {
  if(Object.keys(x).some(k=>!allowed.includes(k))) fail("invalid","Unexpected request field.");
}
export function parseAdminCommand(raw:unknown):AdminCommand|undefined {
  if(!raw||typeof raw!=="object"||Array.isArray(raw)) return undefined;
  const x=raw as Record<string,unknown>;
  if(typeof x.action!=="string"||!["adminInventory","adminAddItem","adminSetUnavailable","adminRepair"].includes(x.action)) return undefined;
  const schoolKey=ident(x.schoolKey);
  if(x.action==="adminInventory") {
    keys(x,["action","schoolKey"]);
    return {action:x.action,schoolKey};
  }
  const base={schoolKey,operationId:ident(x.operationId),deviceId:ident(x.deviceId),reason:reason(x.reason)};
  const common=["action","schoolKey","operationId","deviceId","reason"];
  if(x.action==="adminAddItem") {
    keys(x,[...common,"type","slot","condition"]);
    if((x.type!=="ipad"&&x.type!=="laptop")||x.condition!=="good")
      fail("invalid","Choose a supported type and verified good condition.");
    return {...base,action:x.action,type:x.type,slot:ident(x.slot),condition:x.condition};
  }
  if(x.action==="adminSetUnavailable") {
    keys(x,[...common,"status"]);
    if(x.status!=="maintenance"&&x.status!=="quarantined") fail("invalid","Choose an unavailable status.");
    return {...base,action:x.action,status:x.status};
  }
  keys(x,[...common,"slot","condition"]);
  if(x.condition!=="good") fail("invalid","Repair release requires verified good condition.");
  return {...base,action:"adminRepair",slot:ident(x.slot),condition:x.condition};
}
const hash=(s:string)=>createHash("sha256").update(s).digest("hex");

function assets(config:DocumentData):Asset[] {
  const seen=new Set<string>();
  // Legacy quarantined fixture items may lack a slot; they cannot be released.
  return (config.inventory as Asset[]).map(i=>{
    if(i.slot===undefined) {
      if(i.status==="ready") fail("conflict","Ready inventory requires a verified storage slot.");
    } else {
      const slot=ident(i.slot);
      if(seen.has(slot)) fail("conflict","Storage slots must be unique.");
      seen.add(slot);
    }
    return {id:i.id,type:i.type,status:i.status,...(i.slot===undefined?{}:{slot:i.slot})};
  });
}

/** All reads precede writes. Config is also read by teacher reservation/custody transactions. */
export async function runAdminCommand(db:Firestore,uid:string,c:AdminCommand,now:Date,
  verifyInventory:(config:DocumentData|undefined)=>EquipmentQuantities):Promise<AdminResponse> {
  const root=db.collection("schools").doc(c.schoolKey);
  const configRef=root.collection("equipmentPilot").doc("config");
  return db.runTransaction(async tx=>{
    const [access,grant,configSnap]=await Promise.all([
      tx.get(db.collection("communicationAccess").doc(uid)),
      tx.get(root.collection("equipmentPilotAdminGrants").doc(uid)),
      tx.get(configRef),
    ]);
    const membership=access.data(), permission=grant.data();
    if(membership?.active!==true||membership.schoolKey!==c.schoolKey||
       !["admin","deptLead"].includes(membership.role)||
       permission?.active!==true||permission.adminId!==uid)
      fail("denied","Active school equipment administrator access is required.");
    const config=configSnap.data();
    const beforeCapacity=verifyInventory(config);
    const inventory=assets(config!);
    const held=await tx.get(root.collection("equipmentPilotCustody").limit(64));
    if(held.size>63) fail("conflict","Custody exceeds pilot inventory.");
    const heldDeviceIds=held.docs.map(d=>d.id).sort();
    const response=(next:Asset[],replayed:boolean):AdminResponse=>({inventory:next,heldDeviceIds,replayed});
    if(c.action==="adminInventory") return response(inventory,false);
    const opKey=hash(uid+":"+c.operationId),digest=hash(JSON.stringify(c));
    const receipt=root.collection("equipmentPilotAdminReceipts").doc(opKey);
    const prior=(await tx.get(receipt)).data();
    if(prior) {
      if(prior.adminId!==uid||prior.digest!==digest) fail("conflict","Operation ID was already used.");
      return response(inventory,true);
    }
    const index=inventory.findIndex(i=>i.id===c.deviceId),existing=inventory[index];
    if(heldDeviceIds.includes(c.deviceId)) fail("conflict","Equipment in custody cannot be changed.");
    let next:Asset;
    if(c.action==="adminAddItem") {
      if(existing||inventory.some(i=>i.slot===c.slot)) fail("conflict","Hardware ID or storage slot already exists.");
      next={id:c.deviceId,type:c.type,slot:c.slot,status:"ready"};
    } else {
      if(!existing) fail("conflict","Unknown equipment.");
      if(c.action==="adminRepair") {
        if(existing.status==="ready"||!existing.slot||existing.slot!==c.slot)
          fail("conflict","Confirm the correct storage slot for an unavailable item.");
        next={...existing,status:"ready"};
      } else {
        if(existing.status!=="ready") fail("conflict","Only ready equipment can be marked unavailable.");
        next={...existing,status:c.status};
      }
    }
    // Preserve additional existing inventory fields; never delete or retype assets.
    const rawNext=(config!.inventory as DocumentData[]).map(i=>i.id===c.deviceId?{...i,...next}:i);
    if(c.action==="adminAddItem") rawNext.push(next);
    const nextConfig={...config!,inventory:rawNext};
    const afterCapacity=verifyInventory(nextConfig);
    const nextInventory=assets(nextConfig);
    if(c.action==="adminSetUnavailable") {
      const clock=schoolClock(config!,now);
      const future=await tx.get(root.collection("equipmentPilotSlots")
        .where("slot.date",">=",clock.day).limit(3000));
      if(future.size>=3000) fail("conflict","Too many future ledgers to verify safely.");
      const affected:string[]=[];
      const holds=held.docs.map(d=>d.data());
      for(const doc of future.docs) {
        const data=doc.data(),slot=data.slot;
        if(data.schemaVersion!==1||!slot||slot.schoolId!==c.schoolKey||
           !data.bookings||typeof data.bookings!=="object"||Array.isArray(data.bookings))
          fail("conflict","Slot ledger integrity failure.");
        equipmentSlotKey(slot);
        if(doc.id!==slot.date+"-p"+slot.period) fail("conflict","Slot ledger identity mismatch.");
        if(slot.date===clock.day) {
          const period=config!.periods?.find((p:DocumentData)=>p.period===slot.period);
          if(!Number.isInteger(period?.end)) fail("conflict","Invalid school period.");
          if(period.end<=clock.minute) continue;
        }
        const state:EquipmentSlotState={slot,capacity:beforeCapacity,bookings:data.bookings};
        const before=withPhysicalHolds(state,holds).capacity[next.type];
        const after=withPhysicalHolds({...state,capacity:afterCapacity},holds).capacity[next.type];
        let reserved=0;
        for(const b of Object.values(state.bookings)) {
          if(b.status!=="reserved") continue;
          const n=b.quantities?.[next.type];
          if(!Number.isSafeInteger(n)||n<0) fail("conflict","Invalid reserved quantity.");
          reserved+=n;
        }
        if(after<before&&reserved>after) affected.push(slot.date+" period "+slot.period);
      }
      if(affected.length) fail("capacity","Existing reservations would be affected: "+affected.slice(0,8).join(", ")+
        (affected.length>8?" (and more)":"")+". No changes were made.");
    }
    tx.update(configRef,{inventory:rawNext,inventoryRevision:FieldValue.increment(1)});
    tx.create(receipt,{adminId:uid,digest,action:c.action,deviceId:c.deviceId,at:FieldValue.serverTimestamp()});
    tx.create(root.collection("equipmentPilotAdminEvents").doc(opKey),{
      adminId:uid,action:c.action,deviceId:c.deviceId,reason:c.reason,
      before:existing??null,after:next,at:FieldValue.serverTimestamp(),
    });
    return response(nextInventory,false);
  });
}
