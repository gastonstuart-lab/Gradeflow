/** Stable school resource categories for the isolated pilot, compatible with legacy fixtures. */
import {DocumentData} from "firebase-admin/firestore";
import {EquipmentReservationError, PILOT_MAX_TYPES, validResourceType} from "./equipment_reservations";
export type ResourceCategory = {id:string;label:string;icon?:string};
const defaults:ResourceCategory[]=[{id:"ipad",label:"iPad"},{id:"laptop",label:"Laptop"}];
export function validCategoryLabel(value:unknown):value is string {
  return typeof value==="string"&&value===value.trim()&&value.length>0&&value.length<=60&&
    !/[\u0000-\u001f\u007f]/.test(value);
}
export function categoriesFor(config:DocumentData):ResourceCategory[] {
  const raw=config.categories??defaults;
  if(!Array.isArray(raw)||raw.length<2||raw.length>PILOT_MAX_TYPES)
    throw new EquipmentReservationError("conflict","Invalid resource categories.");
  const ids=new Set<string>(),labels=new Set<string>();
  const result:ResourceCategory[]=[];
  for(const c of raw) {
    if(!c||!validResourceType(c.id)||!validCategoryLabel(c.label)||
        ids.has(c.id)||labels.has(c.label.toLowerCase()))
      throw new EquipmentReservationError("conflict","Invalid or duplicate resource category.");
    ids.add(c.id);labels.add(c.label.toLowerCase());
    result.push({id:c.id,label:c.label,...(typeof c.icon==="string"&&c.icon.length>0&&c.icon.length<=40?{icon:c.icon}:{})});
  }
  if(!ids.has("ipad")||!ids.has("laptop"))
    throw new EquipmentReservationError("conflict","Existing device categories must be retained.");
  return result;
}
