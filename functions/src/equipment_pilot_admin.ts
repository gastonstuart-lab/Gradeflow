/** Isolated administrator transactions. Never exported as a production callable. */
import {createHash} from "node:crypto";
import {Firestore, DocumentData, FieldValue} from "firebase-admin/firestore";
import {EquipmentQuantities, EquipmentReservationError, EquipmentSlotState, equipmentSlotKey, PILOT_MAX_ITEMS, validResourceType} from "./equipment_reservations";
import {categoriesFor, ResourceCategory, validCategoryLabel} from "./equipment_pilot_catalog";
import {schoolClock, withPhysicalHolds} from "./equipment_pilot_custody";
import {AdminItemHistory, readAdminItemHistory} from "./equipment_pilot_admin_history";
import {AdminDayOverview, readAdminDayOverview} from "./equipment_pilot_admin_overview";

type AssetType = string;
type AssetStatus = "ready" | "maintenance" | "quarantined" | "retired";
type Asset = {id:string; type:AssetType; status:AssetStatus; slot?:string};
type Change = {schoolKey:string; operationId:string; deviceId:string; reason:string};
export type AdminCommand = {action:"adminInventory";schoolKey:string}
  | {action:"adminItemHistory";schoolKey:string;deviceId:string}
  | {action:"adminDay";schoolKey:string;date:string}
  | {action:"adminSaveCategory";schoolKey:string;operationId:string;categoryId:string;label:string;icon?:string;reason:string}
  | (Change & {action:"adminAddItem";type:AssetType;slot?:string;condition:"good"})
  | {action:"adminAddBatch";schoolKey:string;operationId:string;type:AssetType;quantity:number;deviceId?:string;slot?:string;reason:string}
  | (Change & {action:"adminSetUnavailable";status:"maintenance"|"quarantined"})
  | (Change & {action:"adminRemoveItem"})
  | (Change & {action:"adminRepair";slot?:string;condition:"good"});
type AdminInventoryResponse = {inventory:Asset[];heldDeviceIds:string[];replayed:boolean;categories:ResourceCategory[];addedIds?:string[]};
export type AdminResponse = AdminInventoryResponse | AdminItemHistory | AdminDayOverview;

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
  if(typeof x.action!=="string"||!["adminInventory","adminItemHistory","adminDay","adminSaveCategory","adminAddItem","adminAddBatch","adminSetUnavailable","adminRemoveItem","adminRepair"].includes(x.action)) return undefined;
  const schoolKey=ident(x.schoolKey);
  if(x.action==="adminInventory") {
    keys(x,["action","schoolKey"]);
    return {action:x.action,schoolKey};
  }
  if(x.action==="adminDay") {
    keys(x,["action","schoolKey","date"]);
    if(typeof x.date!=="string") fail("invalid","Invalid date.");
    equipmentSlotKey({schoolId:schoolKey,date:x.date,period:1});
    return {action:x.action,schoolKey,date:x.date};
  }
  if(x.action==="adminItemHistory") {
    keys(x,["action","schoolKey","deviceId"]);
    return {action:x.action,schoolKey,deviceId:ident(x.deviceId)};
  }
  if(x.action==="adminSaveCategory") {
    keys(x,["action","schoolKey","operationId","categoryId","label","icon","reason"]);
    if(!validResourceType(x.categoryId)||!validCategoryLabel(x.label))
      fail("invalid","Enter a stable lowercase category ID and a label of 1–60 characters.");
    const icon=typeof x.icon==="string"&&/^[a-z0-9_]{1,40}$/.test(x.icon.trim())?x.icon.trim():undefined;
    const note=typeof x.reason==="string"&&x.reason.trim()?reason(x.reason):"Updated category";
    return {action:x.action,schoolKey,operationId:ident(x.operationId),categoryId:x.categoryId,
      label:x.label,...(icon?{icon}:{}),reason:note};
  }
  if(x.action==="adminAddBatch") {
    keys(x,["action","schoolKey","operationId","type","quantity","deviceId","slot","reason"]);
    if(!validResourceType(x.type)) fail("invalid","Choose a supported equipment category.");
    if(typeof x.quantity!=="number"||!Number.isSafeInteger(x.quantity)||x.quantity<1||x.quantity>PILOT_MAX_ITEMS)
      fail("invalid","Enter a quantity between 1 and 200.");
    const deviceId=typeof x.deviceId==="string"&&x.deviceId.trim()?ident(x.deviceId.trim()):undefined;
    if(deviceId&&x.quantity!==1) fail("invalid","Enter quantity 1 when specifying a single asset tag or serial.");
    const slot=typeof x.slot==="string"&&x.slot.trim()?ident(x.slot.trim()):undefined;
    const note=typeof x.reason==="string"&&x.reason.trim()?reason(x.reason):"Added to inventory";
    return {action:"adminAddBatch",schoolKey,operationId:ident(x.operationId),type:x.type,quantity:x.quantity,
      ...(deviceId?{deviceId}:{}),...(slot?{slot}:{}),reason:note};
  }
  const base={schoolKey,operationId:ident(x.operationId),deviceId:ident(x.deviceId),
    reason:typeof x.reason==="string"&&x.reason.trim()?reason(x.reason):"Updated equipment"};
  const common=["action","schoolKey","operationId","deviceId","reason"];
  if(x.action==="adminAddItem") {
    keys(x,[...common,"type","slot","condition"]);
    if(!validResourceType(x.type)||x.condition!=="good")
      fail("invalid","Choose a supported type and verified good condition.");
    const slot=typeof x.slot==="string"&&x.slot.trim()?ident(x.slot.trim()):undefined;
    return {...base,action:x.action,type:x.type,...(slot?{slot}:{}),condition:x.condition};
  }
  if(x.action==="adminSetUnavailable") {
    keys(x,[...common,"status"]);
    if(x.status!=="maintenance"&&x.status!=="quarantined") fail("invalid","Choose an unavailable status.");
    return {...base,action:x.action,status:x.status};
  }
  if(x.action==="adminRemoveItem") {
    keys(x,common);
    return {...base,action:x.action};
  }
  keys(x,[...common,"slot","condition"]);
  if(x.condition!=="good") fail("invalid","Repair release requires verified good condition.");
  const slot=typeof x.slot==="string"&&x.slot.trim()?ident(x.slot.trim()):undefined;
  return {...base,action:"adminRepair",...(slot?{slot}:{}),condition:x.condition};
}
const hash=(s:string)=>createHash("sha256").update(s).digest("hex");

function assets(config:DocumentData):Asset[] {
  const seen=new Set<string>();
  return (config.inventory as Asset[]).map(i=>{
    if(i.slot!==undefined) {
      const slot=ident(i.slot);
      if(seen.has(slot)) fail("conflict","Storage slots must be unique.");
      seen.add(slot);
    }
    return {id:i.id,type:i.type,status:i.status,...(i.slot===undefined?{}:{slot:i.slot})};
  });
}

/** All reads precede writes. Config is also read by teacher reservation/custody transactions. */
export async function runAdminCommand(db:Firestore,uid:string,c:AdminCommand,now:Date,
  verifyInventory:(config:DocumentData|undefined)=>EquipmentQuantities,
  requireStagingFixture=false):Promise<AdminResponse> {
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
       (requireStagingFixture&&membership.equipmentStagingFixture!==true)||
       !["admin","deptLead"].includes(membership.role)||
       permission?.active!==true||permission.adminId!==uid)
      fail("denied","Active school equipment administrator access is required.");
    const config=configSnap.data();
    const beforeCapacity=verifyInventory(config);
    const inventory=assets(config!);
    const categories=categoriesFor(config!);
    const held=await tx.get(root.collection("equipmentPilotCustody").limit(PILOT_MAX_ITEMS+1));
    if(held.size>PILOT_MAX_ITEMS) fail("conflict","Custody exceeds pilot inventory.");
    const heldDeviceIds=held.docs.map(d=>d.id).sort();
    const response=(next:Asset[],replayed:boolean,types=categories,addedIds?:string[]):AdminInventoryResponse=>({
      inventory:next,heldDeviceIds,replayed,categories:types,...(addedIds?{addedIds}:{}),
    });
    if(c.action==="adminInventory") return response(inventory,false);
    if(c.action==="adminDay") return readAdminDayOverview(tx,root,config!,beforeCapacity,
      held.docs.map(d=>({id:d.id,data:d.data()})),c.date,now);
    if(c.action==="adminItemHistory") {
      if(!inventory.some(i=>i.id===c.deviceId)) fail("conflict","Unknown equipment.");
      return readAdminItemHistory(tx,root,c.deviceId,held.docs.find(d=>d.id===c.deviceId)?.data(),now);
    }
    const opKey=hash(uid+":"+c.operationId),digest=hash(JSON.stringify(c));
    const receipt=root.collection("equipmentPilotAdminReceipts").doc(opKey);
    const prior=(await tx.get(receipt)).data();
    if(prior) {
      if(prior.adminId!==uid||prior.digest!==digest) fail("conflict","Operation ID was already used.");
      const replayIds=Array.isArray(prior.addedIds)?prior.addedIds.filter((v:unknown):v is string=>typeof v==="string"):undefined;
      return response(inventory,true,categories,replayIds);
    }
    if(c.action==="adminAddBatch") {
      if(!categories.some(i=>i.id===c.type)) fail("invalid","Unknown equipment category.");
      if(inventory.length+c.quantity>PILOT_MAX_ITEMS) fail("capacity","Adding this batch exceeds the equipment pilot limit.");
      if(c.slot!==undefined&&inventory.some(i=>i.slot===c.slot)) fail("conflict","Storage slot already exists.");
      const existingIds=new Set(inventory.map(i=>i.id.toUpperCase()));
      const prefix=c.type.toUpperCase().replace(/[^A-Z0-9_-]/g,"-");
      const added:Asset[]=[];
      if(c.deviceId) {
        if(existingIds.has(c.deviceId.toUpperCase())) fail("conflict","Hardware ID already exists.");
        added.push({id:c.deviceId,type:c.type,status:"ready",...(c.slot?{slot:c.slot}:{})});
      } else {
        let n=1;
        while(added.length<c.quantity) {
          const candidate=`${prefix}-${String(n).padStart(2,"0")}`;
          n++;
          if(!existingIds.has(candidate.toUpperCase())) {
            existingIds.add(candidate.toUpperCase());
            added.push({id:candidate,type:c.type,status:"ready",...(c.slot&&c.quantity===1?{slot:c.slot}:{})});
          }
        }
      }
      const rawNext=[...(config!.inventory as DocumentData[]),...added];
      const nextConfig={...config!,inventory:rawNext};
      verifyInventory(nextConfig);
      const nextInventory=assets(nextConfig);
      const addedIds=added.map(a=>a.id);
      tx.update(configRef,{inventory:rawNext,inventoryRevision:FieldValue.increment(1)});
      tx.create(receipt,{adminId:uid,digest,action:c.action,type:c.type,quantity:c.quantity,addedIds,at:FieldValue.serverTimestamp()});
      tx.create(root.collection("equipmentPilotAdminEvents").doc(opKey),{
        adminId:uid,action:c.action,type:c.type,quantity:c.quantity,addedIds,reason:c.reason,
        at:FieldValue.serverTimestamp(),
      });
      return response(nextInventory,false,categories,addedIds);
    }
    if(c.action==="adminSaveCategory") {
      const existing=categories.find(i=>i.id===c.categoryId);
      const next:ResourceCategory={id:c.categoryId,label:c.label,...(c.icon?{icon:c.icon}:{})};
      const updated=existing?categories.map(i=>i.id===next.id?next:i):[...categories,next];
      const validated=categoriesFor({...config!,categories:updated});
      tx.update(configRef,{categories:validated,inventoryRevision:FieldValue.increment(1)});
      tx.create(receipt,{adminId:uid,digest,action:c.action,categoryId:c.categoryId,at:FieldValue.serverTimestamp()});
      tx.create(root.collection("equipmentPilotAdminEvents").doc(opKey),{
        adminId:uid,action:c.action,categoryId:c.categoryId,reason:c.reason,
        before:existing??null,after:next,at:FieldValue.serverTimestamp(),
      });
      return response(inventory,false,validated);
    }
    const index=inventory.findIndex(i=>i.id===c.deviceId),existing=inventory[index];
    if(heldDeviceIds.includes(c.deviceId)) fail("conflict","Equipment in custody cannot be changed.");
    if(c.action==="adminRemoveItem") {
      if(!existing) fail("conflict","Unknown equipment.");
      const [evSnap, evArrSnap] = await Promise.all([
        tx.get(root.collection("equipmentPilotEvents").where("deviceId","==",c.deviceId).limit(1)),
        tx.get(root.collection("equipmentPilotEvents").where("deviceIds","array-contains",c.deviceId).limit(1)),
      ]);
      const hasHistory = !evSnap.empty || !evArrSnap.empty;
      const rawNext = hasHistory
        ? (config!.inventory as DocumentData[]).map(i=>i.id===c.deviceId?{...i,status:"retired"}:i)
        : (config!.inventory as DocumentData[]).filter(i=>i.id!==c.deviceId);
      const nextConfig={...config!,inventory:rawNext};
      const afterCapacity=verifyInventory(nextConfig);
      const nextInventory=assets(nextConfig);
      if(existing.status==="ready") {
        const clock=schoolClock(config!,now);
        const future=await tx.get(root.collection("equipmentPilotSlots").where("slot.date",">=",clock.day).limit(3000));
        const affected:string[]=[];
        const holds=held.docs.map(d=>d.data());
        for(const doc of future.docs) {
          const data=doc.data(),slot=data.slot;
          if(!data||!slot||!data.bookings) continue;
          if(slot.date===clock.day) {
            const period=config!.periods?.find((p:DocumentData)=>p.period===slot.period);
            if(Number.isInteger(period?.end)&&period.end<=clock.minute) continue;
          }
          const state:EquipmentSlotState={slot,capacity:beforeCapacity,bookings:data.bookings};
          const before=withPhysicalHolds(state,holds).capacity[existing.type];
          const after=withPhysicalHolds({...state,capacity:afterCapacity},holds).capacity[existing.type];
          let reserved=0;
          for(const b of Object.values(state.bookings)) {
            if(b.status!=="reserved") continue;
            reserved+=(b.quantities?.[existing.type]??0);
          }
          if(after<before&&reserved>after) affected.push(slot.date+" period "+slot.period);
        }
        if(affected.length) fail("capacity","Existing reservations would be affected: "+affected.slice(0,8).join(", ")+".");
      }
      tx.update(configRef,{inventory:rawNext,inventoryRevision:FieldValue.increment(1)});
      tx.create(receipt,{adminId:uid,digest,action:c.action,deviceId:c.deviceId,at:FieldValue.serverTimestamp()});
      tx.create(root.collection("equipmentPilotAdminEvents").doc(opKey),{
        adminId:uid,action:c.action,deviceId:c.deviceId,reason:c.reason,
        before:existing,after:hasHistory?{...existing,status:"retired"}:null,at:FieldValue.serverTimestamp(),
      });
      return response(nextInventory,false);
    }
    let next:Asset;
    if(c.action==="adminAddItem") {
      if(!categories.some(i=>i.id===c.type)) fail("invalid","Unknown equipment category.");
      if(existing||(c.slot!==undefined&&inventory.some(i=>i.slot===c.slot))) fail("conflict","Hardware ID or storage slot already exists.");
      next={id:c.deviceId,type:c.type,status:"ready",...(c.slot?{slot:c.slot}:{})};
    } else {
      if(!existing) fail("conflict","Unknown equipment.");
      if(c.action==="adminRepair") {
        if(existing.status==="ready") fail("conflict","Equipment is already ready.");
        if(existing.slot!==undefined&&c.slot!==undefined&&existing.slot!==c.slot)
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
          const n=b.quantities?.[next.type]??0;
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
