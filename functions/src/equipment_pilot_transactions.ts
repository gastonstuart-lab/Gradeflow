/** Isolated Equipment pilot. Not exported from functions/src/index.ts. */
import {changeCustody, CustodyCommand, withPhysicalHolds, schoolClock} from "./equipment_pilot_custody";
import {AdminResponse, parseAdminCommand, runAdminCommand} from "./equipment_pilot_admin";
import {categoriesFor, ResourceCategory} from "./equipment_pilot_catalog";
import {createHash} from "node:crypto";
import {App} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore, FieldValue, DocumentData, Transaction} from "firebase-admin/firestore";
import {
  EquipmentQuantities, EquipmentSlotState, EquipmentReservationError,
  equipmentSlotKey, remainingEquipment, reserveEquipmentInSlot, cancelEquipmentInSlot,
  PILOT_MAX_ITEMS, PILOT_MAX_TYPES, validResourceType,
} from "./equipment_reservations";

export const PILOT_PROJECT = "demo-gradeflow-equipment";
export const EQUIPMENT_STAGING_PROJECT = "gradeflow-staging-20261204";
export const EQUIPMENT_LIVE_PROJECT = "gradeflow-20260113";
const idPattern = /^[A-Za-z0-9_-]{1,100}$/;
const hash = (value: string) => createHash("sha256").update(value).digest("hex");
function fail(code: "invalid" | "denied" | "conflict" | "capacity", message: string): never {
  throw new EquipmentReservationError(code, message);
}
function id(value: unknown): string {
  if (typeof value !== "string" || !idPattern.test(value) ||
      ["__proto__", "constructor", "prototype"].includes(value)) fail("invalid", "Invalid identifier.");
  return value;
}
function record(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) fail("invalid", "Expected an object.");
  return value as Record<string, unknown>;
}
function assertKeys(obj: Record<string, unknown>, keys: string[]): void {
  if (Object.keys(obj).some(k => !keys.includes(k))) fail("invalid", "Unexpected request field.");
}
function qty(value: unknown): EquipmentQuantities {
  const x = record(value);
  const entries=Object.entries(x).sort(([a],[b])=>a.localeCompare(b));
  if(entries.length>PILOT_MAX_TYPES||entries.some(([k,v])=>!validResourceType(k)||
      typeof v!=="number"||!Number.isSafeInteger(v)||v<0||v>PILOT_MAX_ITEMS))
    fail("invalid","Invalid equipment counts.");
  const quantities=Object.fromEntries(entries) as EquipmentQuantities;
  const total=Object.values(quantities).reduce((a,b)=>a+b,0);
  if(total<1||total>PILOT_MAX_ITEMS) fail("invalid","Invalid equipment counts.");
  return quantities;
}
function date(value: unknown): string {
  if (typeof value !== "string") fail("invalid", "Invalid date.");
  equipmentSlotKey({schoolId: "pilot", date: value, period: 1});
  return value;
}
function periods(value: unknown): number[] {
  if (!Array.isArray(value) || !value.length || value.length > 8 ||
      value.some(p => typeof p !== "number" || !Number.isInteger(p) || p < 1 || p > 8) ||
      new Set(value).size !== value.length) fail("invalid", "Invalid periods.");
  return [...value].sort((a,b) => a-b);
}
type Command = CustodyCommand
  | {action:"reserve"; operationId:string; schoolKey:string; date:string; periods:number[];
      classId?:string; periodClasses?:Record<string,string>; quantities:EquipmentQuantities}
  | {action:"cancel"; operationId:string; schoolKey:string; bookingId:string}
  | {action:"availability"; schoolKey:string; date:string; periods:number[]}
  | {action:"day"; schoolKey:string; date:string};
function command(raw: unknown): Command {
  const x = record(raw);
  const schoolKey = id(x.schoolKey);
  if (x.action === "pickup") {
    assertKeys(x,["action","schoolKey","operationId","bookingId","deviceId","deviceIds"]);
    let deviceIds: string[] | undefined;
    if (x.deviceIds !== undefined) {
      if (!Array.isArray(x.deviceIds) || x.deviceIds.length < 1 || x.deviceIds.length > 60) {
        fail("invalid", "Invalid device list.");
      }
      deviceIds = x.deviceIds.map(v => id(v));
    }
    const deviceId = x.deviceId !== undefined ? id(x.deviceId) : undefined;
    if (!deviceId && !deviceIds) fail("invalid", "Device identifier is required.");
    return {action:x.action,schoolKey,operationId:id(x.operationId),bookingId:id(x.bookingId),
      ...(deviceId ? {deviceId} : {}), ...(deviceIds ? {deviceIds} : {})};
  }
  if (x.action === "assign" || x.action === "return") {
    const extra = x.action === "assign" ? ["studentId"] : ["condition"];
    assertKeys(x,["action","schoolKey","operationId","bookingId","deviceId",...extra]);
    return {action:x.action,schoolKey,operationId:id(x.operationId),bookingId:id(x.bookingId),
      deviceId:id(x.deviceId),...(x.action === "assign" ? {studentId:id(x.studentId)} : {}),
      ...(x.action === "return" ? {condition:id(x.condition)} : {})};
  }
  if (x.action === "reserve") {
    assertKeys(x, ["action","operationId","schoolKey","date","periods","classId","periodClasses","quantities"]);
    const ps = periods(x.periods);
    const classId = typeof x.classId === "string" && x.classId.trim() ? id(x.classId.trim()) : undefined;
    let periodClasses: Record<string, string> | undefined;
    if (x.periodClasses !== undefined) {
      const rawMap = record(x.periodClasses);
      const entries: [string, string][] = [];
      for (const [k, v] of Object.entries(rawMap)) {
        const p = Number(k);
        if (!Number.isInteger(p) || !ps.includes(p)) fail("invalid", "Period class must match a selected period.");
        if (typeof v === "string" && v.trim()) entries.push([String(p), id(v.trim())]);
      }
      if (entries.length > 0) periodClasses = Object.fromEntries(entries);
    }
    return {action:x.action, operationId:id(x.operationId), schoolKey, date:date(x.date),
      periods:ps, ...(classId ? {classId} : {}), ...(periodClasses ? {periodClasses} : {}),
      quantities:qty(x.quantities)};
  }
  if (x.action === "cancel") {
    assertKeys(x, ["action","operationId","schoolKey","bookingId"]);
    return {action:x.action, operationId:id(x.operationId), schoolKey, bookingId:id(x.bookingId)};
  }
  if (x.action === "availability") {
    assertKeys(x, ["action","schoolKey","date","periods"]);
    return {action:x.action, schoolKey, date:date(x.date), periods:periods(x.periods)};
  }
  if (x.action === "day") {
    assertKeys(x, ["action","schoolKey","date"]);
    return {action:x.action,schoolKey,date:date(x.date)};
  }
  return fail("invalid", "Unknown operation.");
}
type Booking = {id:string; teacherId:string; classId?:string; periodClasses?:Record<string,string>;
  date:string; periods:number[]; quantities:EquipmentQuantities; items?:unknown[];
  status:"reserved"|"cancelled"|"collected"|"completed"};
type Availability = {date:string; slots:{period:number; remaining:EquipmentQuantities; startMinute?:number; endMinute?:number}[]};
type LinkedLesson = {period:number;classId:string;label:string};
type OwnClass = {classId:string;label:string};
type Response = AdminResponse | {booking:Booking; replayed:boolean} | Availability |
  (Availability & {bookings:Booking[]; bookingOpen:boolean; categories:ResourceCategory[]; lessons:LinkedLesson[]; ownClasses?:OwnClass[]; openPeriod?:number|null; schoolMinute?:number; schoolTimeZone?:string; suggestedDeviceIds?:string[]; suggestedDeviceTypes?:Record<string,string>; recentReturnDeviceIds?:string[]});

function verifiedInventory(config: DocumentData | undefined): EquipmentQuantities {
  if (config?.enabled !== true || config?.schemaVersion !== 1 ||
      !Array.isArray(config.inventory) || config.inventory.length > PILOT_MAX_ITEMS)
    fail("denied", "Verified pilot inventory is unavailable.");
  const seen = new Set<string>();
  const counts:Record<string,number> = Object.fromEntries(categoriesFor(config).map(c=>[c.id,0]));
  for (const raw of config.inventory) {
    const item = record(raw);
    const key = id(item.id);
    if (seen.has(key) || !validResourceType(item.type) || !Object.hasOwn(counts,item.type) ||
        (item.status !== "ready" && item.status !== "quarantined" && item.status !== "maintenance" && item.status !== "retired"))
      fail("conflict", "Invalid inventory configuration.");
    seen.add(key);
    if (item.status === "ready") counts[item.type]++;
  }
  return counts;
}
// The school controls its booking window and closed dates. This pilot uses a
// bounded date window; rolling local-time horizons/holiday imports are future work.
function bookingOpen(config:DocumentData, day:string):boolean {
  const from = date(config.bookingStart);
  const to = date(config.bookingEnd);
  if (from > to || !Array.isArray(config.closedDates) ||
      config.closedDates.length > 366) fail("conflict","Invalid booking calendar.");
  const closed = config.closedDates.map(date);
  return day >= from && day <= to && !closed.includes(day);
}
/** One unambiguous, exactly linked class per school period; missing timetable stays read-only. */
function linkedClassIds(timetable:DocumentData|undefined,config:DocumentData,uid:string,day:string):Map<number,string> {
  const linked=new Map<number,string>();
  if(timetable?.ownerId!==uid||timetable?.schemaVersion!==1||
     !Array.isArray(timetable.versions)||!Array.isArray(config.periods)||config.periods.length!==8)
    return linked;
  const version=timetable.versions.find((v:DocumentData)=>v?.id===timetable.selectedId);
  if(!version||!Array.isArray(version.lessons)||version.lessons.length>1000) return linked;
  const weekday=(new Date(day+"T00:00:00Z").getUTCDay()+6)%7;
  for(let p=1;p<=8;p++) {
    const slot=config.periods[p-1];
    if(!slot||slot.period!==p||!Number.isInteger(slot.start)||!Number.isInteger(slot.end)||
       slot.start<0||slot.end>1440||slot.end<=slot.start) continue;
    const exactMatches=version.lessons.filter((l:DocumentData)=>
      l?.day===weekday&&l.start===slot.start&&l.end===slot.end);
    let candidateClassIds = exactMatches
      .map((l:DocumentData)=>l?.classId)
      .filter((k:unknown):k is string=>typeof k==="string"&&idPattern.test(k)&&!["__proto__","constructor","prototype"].includes(k));
    if(exactMatches.length===0) {
      // Fallback when timetable lesson times differ slightly from bell slots:
      // accept a single unambiguous overlapping lesson with a valid classId.
      const overlapping=version.lessons.filter((l:DocumentData)=>
        l?.day===weekday&&Number.isInteger(l.start)&&Number.isInteger(l.end)&&
        l.start<slot.end&&l.end>slot.start);
      candidateClassIds = overlapping
        .map((l:DocumentData)=>l?.classId)
        .filter((k:unknown):k is string=>typeof k==="string"&&idPattern.test(k)&&!["__proto__","constructor","prototype"].includes(k));
    }
    const unique=new Set(candidateClassIds);
    if(unique.size!==1) continue;
    linked.set(p,candidateClassIds[0]);
  }
  return linked;
}
function activeClass(data:DocumentData|undefined,uid:string,classId:string):boolean {
  return !!data&&data.teacherId===uid&&data.classId===classId&&
    data.isArchived!==true&&data.isDeleted!==true;
}
function assertLesson(classesById:Map<string,DocumentData|undefined>,timetable:DocumentData|undefined,
  config:DocumentData,uid:string,c:Extract<Command,{action:"reserve"}>):void {
  for(const cid of classesById.keys()) {
    if(!activeClass(classesById.get(cid),uid,cid))
      fail("denied","Class is unavailable or outside this teacher's account.");
  }
  if(timetable===undefined) return;
  const linked=linkedClassIds(timetable,config,uid,c.date);
  for(const p of c.periods) {
    const linkedClass=linked.get(p);
    if(linkedClass===undefined) continue;
    const chosen=c.periodClasses?.[String(p)]??c.classId;
    if(chosen!==undefined&&chosen!==linkedClass)
      fail("denied","Selected period is linked to a different class.");
  }
}
function slotState(data:DocumentData|undefined, schoolId:string, day:string, period:number,
  capacity:EquipmentQuantities):EquipmentSlotState {
  const slot = {schoolId,date:day,period};
  if (!data) return {slot,capacity,bookings:{}};
  if (data.schemaVersion !== 1 || data.slot?.schoolId !== schoolId ||
      data.slot?.date !== day || data.slot?.period !== period ||
      !data.bookings || typeof data.bookings !== "object" || Array.isArray(data.bookings))
    fail("conflict","Slot ledger integrity failure.");
  const bookings = data.bookings as EquipmentSlotState["bookings"];
  if (Object.keys(bookings).length > 200) fail("conflict","Pilot ledger limit reached.");
  return {slot,capacity,bookings};
}

function assertLocalPilot(app:App):void {
  if (app.options.projectId !== PILOT_PROJECT ||
      process.env.FIRESTORE_EMULATOR_HOST !== "127.0.0.1:18186" ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST !== "127.0.0.1:19096")
    throw new Error("Equipment pilot must run on its dedicated local emulators.");
}

/** Pure fail-closed guard. Never accepts an arbitrary project or emulator. */
export function equipmentStagingPermitted(projectId:unknown,env:Record<string,string|undefined>):boolean {
  return projectId===EQUIPMENT_STAGING_PROJECT &&
    env.GCLOUD_PROJECT===EQUIPMENT_STAGING_PROJECT &&
    (env.GOOGLE_CLOUD_PROJECT===undefined||env.GOOGLE_CLOUD_PROJECT===EQUIPMENT_STAGING_PROJECT) &&
    env.GRADEFLOW_EQUIPMENT_STAGING_ENABLED==="true" &&
    env.FIRESTORE_EMULATOR_HOST===undefined && env.FIREBASE_AUTH_EMULATOR_HOST===undefined &&
    env.FUNCTIONS_EMULATOR===undefined;
}
/** Pure fail-closed guard for owner-authorized live production Equipment callable. */
export function equipmentLivePermitted(projectId:unknown,env:Record<string,string|undefined>):boolean {
  return projectId===EQUIPMENT_LIVE_PROJECT &&
    env.GCLOUD_PROJECT===EQUIPMENT_LIVE_PROJECT &&
    (env.GOOGLE_CLOUD_PROJECT===undefined||env.GOOGLE_CLOUD_PROJECT===EQUIPMENT_LIVE_PROJECT) &&
    env.GRADEFLOW_EQUIPMENT_LIVE_ENABLED==="true" &&
    env.FIRESTORE_EMULATOR_HOST===undefined && env.FIREBASE_AUTH_EMULATOR_HOST===undefined &&
    env.FUNCTIONS_EMULATOR===undefined;
}
function assertStaging(app:App):void {
  if(!equipmentStagingPermitted(app.options.projectId,process.env))
    fail("denied","Equipment staging is not enabled on this project.");
}
function assertLive(app:App):void {
  if(!equipmentLivePermitted(app.options.projectId,process.env))
    fail("denied","Equipment Centre is not enabled on this project.");
}
async function verifiedUid(app:App,token:string|undefined):Promise<string> {
  if (!token) fail("denied","Sign in is required.");
  try { return id((await getAuth(app).verifyIdToken(token,true)).uid); }
  catch { return fail("denied","Sign in is required."); }
}
function stagingInventory(config:DocumentData|undefined):EquipmentQuantities {
  if(config?.equipmentStagingFixture!==true)
    fail("denied","Fictional staging inventory is required.");
  return verifiedInventory(config);
}

/** Only accepts verified Auth-emulator ID tokens on the dedicated local project. */
export function isolatedEquipmentPilot(app:App,clock:()=>Date=()=>new Date()) {
  assertLocalPilot(app);
  return async (token:string|undefined,raw:unknown):Promise<Response>=>{
    assertLocalPilot(app);
    return runEquipment(app,await verifiedUid(app,token),raw,clock,false);
  };
}

type StagingContext={schoolKey:string;teacher:boolean;administrator:boolean;schoolToday:string};
type StagingResponse=Response|StagingContext;

/** Derive school from current membership; never trust school, UID, or role in input. */
async function runAuthenticatedProtocol(app:App,uid:string,raw:unknown,clock:()=>Date,
  staging:boolean):Promise<StagingResponse>{
  const incoming=record(raw);
  if(incoming.expectedUid!==uid) fail("denied","Account changed. Reopen Equipment Centre.");
  const {expectedUid: _expectedUid,...input}=incoming;
  if(Object.hasOwn(input,"schoolKey")||Object.hasOwn(input,"teacherId")||
     Object.hasOwn(input,"adminId")||Object.hasOwn(input,"uid")||Object.hasOwn(input,"role"))
    fail("invalid","Identity is supplied by the server.");
  const db=getFirestore(app);
  const accessRef=db.collection("communicationAccess").doc(uid);
  const context=await db.runTransaction(async tx=>{
    const membership=(await tx.get(accessRef)).data();
    if(membership?.active!==true||(staging&&membership.equipmentStagingFixture!==true)||
       !["teacher","admin","deptLead"].includes(membership.role))
      fail("denied",staging
        ?"Active fictional school membership is required."
        :"Active school membership is required.");
    const schoolKey=id(membership.schoolKey);
    const root=db.collection("schools").doc(schoolKey);
    const [teacher,admin,configSnap]=await Promise.all([
      tx.get(root.collection("equipmentPilotGrants").doc(uid)),
      tx.get(root.collection("equipmentPilotAdminGrants").doc(uid)),
      tx.get(root.collection("equipmentPilot").doc("config"))]);
    const config=configSnap.data();
    (staging?stagingInventory:verifiedInventory)(config);
    const teacherAllowed=teacher.data()?.active===true&&teacher.data()?.teacherId===uid;
    const adminAllowed=["admin","deptLead"].includes(membership.role)&&
      admin.data()?.active===true&&admin.data()?.adminId===uid;
    if(!teacherAllowed&&!adminAllowed)
      fail("denied",staging?"Equipment staging grant is required.":"Equipment Centre access grant is required.");
    return {schoolKey,teacher:teacherAllowed,administrator:adminAllowed,
      schoolToday:schoolClock(config!,clock()).day};
  });
  if(input.action==="context"){
    assertKeys(input,["action"]);
    return context;
  }
  // The transaction rechecks membership, grant and config on
  // every operation, including exact retries after a lost response.
  // An expected school is only a session fence, never an authority. A
  // school reassignment cannot silently redirect an outstanding operation.
  if(input.expectedSchool!==context.schoolKey)
    fail("denied","School access changed. Reopen Equipment Centre.");
  const {expectedSchool: _expectedSchool,...operation}=input;
  return runEquipment(app,uid,{...operation,schoolKey:context.schoolKey},clock,staging);
}

/** Authenticated staging implementation. Not registered in the production entry. */
export function stagingEquipmentPilot(app:App,clock:()=>Date=()=>new Date()){
  assertStaging(app);
  return async(token:string|undefined,raw:unknown):Promise<StagingResponse>=>{
    assertStaging(app);
    return runAuthenticatedProtocol(app,await verifiedUid(app,token),raw,clock,true);
  };
}

/** Authenticated live implementation gated by project ID and kill switch env. */
export function liveEquipmentPilot(app:App,clock:()=>Date=()=>new Date()){
  assertLive(app);
  return async(token:string|undefined,raw:unknown):Promise<StagingResponse>=>{
    assertLive(app);
    return runAuthenticatedProtocol(app,await verifiedUid(app,token),raw,clock,false);
  };
}

/** Test the same staging protocol using real emulator Auth and Firestore only. */
export function isolatedEquipmentStagingProtocol(app:App,clock:()=>Date=()=>new Date()){
  assertLocalPilot(app);
  return async(token:string|undefined,raw:unknown):Promise<StagingResponse>=>{
    assertLocalPilot(app);
    return runAuthenticatedProtocol(app,await verifiedUid(app,token),raw,clock,true);
  };
}

async function runEquipment(app:App,uid:string,raw:unknown,clock:()=>Date,
  staging:boolean):Promise<Response>{
    const db=getFirestore(app);
    const verify=staging?stagingInventory:verifiedInventory;
    const admin = parseAdminCommand(raw);
    if (admin) return runAdminCommand(db,uid,admin,clock(),verify,staging);
    const c = command(raw);
    const root = db.collection("schools").doc(c.schoolKey);
    const configRef = root.collection("equipmentPilot").doc("config");
    const accessRef = db.collection("communicationAccess").doc(uid);
    const grantRef = root.collection("equipmentPilotGrants").doc(uid);
    const actor = {id:uid,schoolId:c.schoolKey};
    return db.runTransaction(async (tx:Transaction):Promise<Response> => {
      const [access,grant,configSnap] = await Promise.all([
        tx.get(accessRef),tx.get(grantRef),tx.get(configRef)]);
      const membership = access.data();
      if (membership?.active !== true || membership.schoolKey !== c.schoolKey ||
          (staging && membership.equipmentStagingFixture !== true) ||
          !["teacher","deptLead","admin"].includes(membership.role) ||
          grant.data()?.active !== true || grant.data()?.teacherId !== uid)
        fail("denied","Active equipment pilot school access is required.");
      const config = configSnap.data();
      const capacity = verify(config);
      const held=await tx.get(root.collection("equipmentPilotCustody").limit(PILOT_MAX_ITEMS+1));
      if(held.size>PILOT_MAX_ITEMS) fail("conflict","Custody exceeds pilot inventory.");
      const holds=held.docs.map(d=>d.data());
      const physicalSlot=(data:DocumentData|undefined,day:string,p:number)=>
        withPhysicalHolds(slotState(data,c.schoolKey,day,p,capacity),holds);
      const ledger = (day:string,p:number) => root.collection("equipmentPilotSlots").doc(day+"-p"+p);
      if (c.action === "availability" || c.action === "day") {
        const selected = c.action === "day" ? [1,2,3,4,5,6,7,8] : c.periods;
        const slots = await Promise.all(selected.map(async p => {
          const snap = await tx.get(ledger(c.date,p));
          const periodCfg = Array.isArray(config?.periods)
            ? config!.periods.find((s: DocumentData) => s?.period === p)
            : undefined;
          const hasWindow = periodCfg && Number.isInteger(periodCfg.start) && Number.isInteger(periodCfg.end);
          return {
            period: p,
            remaining: remainingEquipment(physicalSlot(snap.data(), c.date, p)),
            ...(hasWindow ? { startMinute: periodCfg.start as number, endMinute: periodCfg.end as number } : {}),
          };
        }));
        if (c.action === "availability") return {date:c.date,slots};
        // A teacher gets only their own records, including cancelled reservations.
        // Student choices are scoped to the owner's booked class only. They
        // never appear in school-wide availability or another teacher's day.
        const own = await tx.get(root.collection("equipmentPilotBookings")
          .where("teacherId","==",uid).where("date","==",c.date).limit(201));
        if (own.size > 200) fail("conflict","Day booking list exceeds pilot limit.");
        const rosters=new Map<string,Promise<{id:string;label:string}[]>>();
        const rosterFor=(classId:string)=>{
          if(!rosters.has(classId)) rosters.set(classId,(async()=>{
            const clsRef=db.collection("users").doc(uid).collection("classes").doc(classId);
            const cls=(await tx.get(clsRef)).data();
            if(!cls||cls.teacherId!==uid||cls.classId!==classId||cls.isArchived===true||cls.isDeleted===true) return [];
            const students=await tx.get(clsRef.collection("students").limit(201));
            if(students.size>200) fail("conflict","Pilot class roster exceeds its limit.");
            return students.docs.filter(s=>s.data().studentId===s.id&&s.data().classId===classId&&
              s.data().isArchived!==true&&s.data().isDeleted!==true).map(s=>{
              const data=s.data();
              const label=[data.englishFirstName,data.englishLastName].filter(v=>typeof v==="string").join(" ").trim();
              return {id:s.id,label:label||s.id};
            }).sort((a,b)=>a.label.localeCompare(b.label)||a.id.localeCompare(b.id));
          })());
          return rosters.get(classId)!;
        };
        const bookings = (await Promise.all(own.docs.map(async doc => {
          const b = doc.data() as Booking;
          if (b.teacherId !== uid || b.date !== c.date || b.id !== doc.id)
            fail("conflict","Booking integrity failure.");
          const classIdsForRoster = new Set<string>([
            ...(typeof b.classId === "string" && b.classId ? [b.classId] : []),
            ...(b.periodClasses ? Object.values(b.periodClasses) : []),
          ]);
          const combinedRoster: {id:string;label:string}[] = [];
          const seenStudents = new Set<string>();
          for (const cid of classIdsForRoster) {
            for (const s of await rosterFor(cid)) {
              if (seenStudents.add(s.id)) combinedRoster.push(s);
            }
          }
          const compatClassId = typeof b.classId === "string" && b.classId.length > 0
            ? b.classId
            : (b.periodClasses ? Object.values(b.periodClasses)[0] : undefined) ?? "no-class";
          return {id:b.id,teacherId:b.teacherId,
            classId:compatClassId,
            ...(b.periodClasses?{periodClasses:b.periodClasses}:{}),
            date:b.date,roster:combinedRoster,
            periods:b.periods,quantities:b.quantities,status:b.status,items:(b.items ?? []).map(raw=>{
              const item=raw as DocumentData;
              const asset=config!.inventory.find((a:DocumentData)=>a.id===item.deviceId);
              const assignedSlot=typeof asset?.slot==="string"?asset.slot:item.assignedSlot;
              return {...item,
                ...(typeof assignedSlot==="string"?{assignedSlot}:{}),
                overdue:item.state!=="returned"&&typeof item.dueAt?.toMillis==="function"&&
                  item.dueAt.toMillis()<clock().getTime()};
            })};
        }))).sort((a,b) => a.periods[0]-b.periods[0] || a.id.localeCompare(b.id));
        const teacherRoot=db.collection("users").doc(uid);
        const timetable=(await tx.get(teacherRoot.collection("teacherTimetableSync").doc("current"))).data();
        const linked=linkedClassIds(timetable,config!,uid,c.date);
        const classes=new Map<string,DocumentData|undefined>();
        for(const classId of new Set(linked.values()))
          classes.set(classId,(await tx.get(teacherRoot.collection("classes").doc(classId))).data());
        const lessons:LinkedLesson[]=[];
        for(const [period,classId] of linked) {
          const cls=classes.get(classId);
          if(!activeClass(cls,uid,classId)) continue;
          const label=[cls!.className,cls!.subject].filter(v=>typeof v==="string"&&v.trim())
            .join(" · ").trim().slice(0,160);
          lessons.push({period,classId,label:label||classId});
        }
        const ownClasses:OwnClass[]=[];
        if(timetable===undefined||linked.size<8) {
          const ownClassDocs=await tx.get(teacherRoot.collection("classes").limit(100));
          for(const doc of ownClassDocs.docs) {
            const cls=doc.data();
            if(!activeClass(cls,uid,doc.id)) continue;
            const label=[cls.className,cls.subject].filter(v=>typeof v==="string"&&v.trim())
              .join(" · ").trim().slice(0,160);
            ownClasses.push({classId:doc.id,label:label||doc.id});
          }
          ownClasses.sort((a,b)=>a.label.localeCompare(b.label)||a.classId.localeCompare(b.classId));
        }
        const sc = schoolClock(config!, clock());
        const openPeriodSlot = sc.day === c.date && Array.isArray(config?.periods)
          ? config!.periods.find((s: DocumentData) =>
              s && Number.isInteger(s.period) && Number.isInteger(s.start) && Number.isInteger(s.end) &&
              sc.minute >= s.start && sc.minute < s.end)
          : undefined;
        const heldIds = new Set(held.docs.map(d => d.id));
        const returnedTodayMs = new Map<string, number>();
        for (const doc of own.docs) {
          const bData = doc.data();
          const times = bData.custodyTimes as Record<string, DocumentData> | undefined;
          if (!times) continue;
          for (const [devId, entry] of Object.entries(times)) {
            const retAt = entry?.returnedAt;
            if (retAt && typeof retAt.toMillis === "function") {
              const ms = retAt.toMillis();
              const prev = returnedTodayMs.get(devId);
              if (prev === undefined || ms > prev) returnedTodayMs.set(devId, ms);
            }
          }
        }
        const cartReadyIds: string[] = [];
        const suggestedDeviceTypes: Record<string, string> = {};
        const recentReturnEntries: { id: string; ms: number }[] = [];
        for (const rawItem of config!.inventory as DocumentData[]) {
          if (rawItem?.status !== "ready" || typeof rawItem.id !== "string") continue;
          if (heldIds.has(rawItem.id)) continue;
          if (!validResourceType(rawItem.type)) continue;
          suggestedDeviceTypes[rawItem.id] = rawItem.type;
          const retMs = returnedTodayMs.get(rawItem.id);
          if (retMs !== undefined) {
            recentReturnEntries.push({ id: rawItem.id, ms: retMs });
          } else {
            cartReadyIds.push(rawItem.id);
          }
        }
        recentReturnEntries.sort((a, b) => a.ms - b.ms || a.id.localeCompare(b.id));
        const recentReturnIds = recentReturnEntries.map(e => e.id);
        return {date:c.date,slots,bookings,bookingOpen:bookingOpen(config!,c.date),
          categories:categoriesFor(config!),lessons,
          ...(ownClasses.length>0?{ownClasses}:{}),
          openPeriod: openPeriodSlot ? (openPeriodSlot.period as number) : null,
          schoolMinute: sc.minute,
          schoolToday: sc.day,
          schoolTimeZone: config!.timeZone as string,
          suggestedDeviceIds: [...cartReadyIds, ...recentReturnIds],
          suggestedDeviceTypes,
          recentReturnDeviceIds: recentReturnIds};
      }
      const opKey = hash(uid+":"+c.operationId);
      const digest = hash(JSON.stringify(c));
      const receipt = root.collection("equipmentPilotReceipts").doc(opKey);
      const bookingId = c.action === "reserve" ? opKey : c.bookingId;
      const bookingRef = root.collection("equipmentPilotBookings").doc(bookingId);
      const [prior,bookingSnap] = await Promise.all([tx.get(receipt),tx.get(bookingRef)]);
      if (prior.exists) {
        if (prior.data()?.digest !== digest || prior.data()?.teacherId !== uid)
          fail("conflict","Operation ID was already used.");
        const current = bookingSnap.data() as Booking|undefined;
        if (!current || current.teacherId !== uid) fail("conflict","Receipt integrity failure.");
        return {booking:current,replayed:true};
      }
      if (c.action === "pickup" || c.action === "assign" || c.action === "return") {
        const updated = await changeCustody({tx,root,configRef,config:config!,bookingRef,
          booking:bookingSnap.data(),receipt,digest,uid,command:c,now:clock(),
          remainingForPeriod: async (day, p) =>
            remainingEquipment(physicalSlot((await tx.get(ledger(day, p))).data(), day, p))});
        return {booking:updated as Booking,replayed:false};
      }
      let booking:Booking;
      if (c.action === "reserve") {
        if (bookingSnap.exists) fail("conflict","Booking ID already exists.");
        if (!bookingOpen(config!,c.date)) fail("denied","School booking calendar is closed for this date.");
        const sc = schoolClock(config!, clock());
        if (c.date < sc.day) fail("denied", "Cannot reserve a past school date.");
        if (c.date === sc.day && Array.isArray(config?.periods)) {
          for (const p of c.periods) {
            const pSlot = config!.periods.find((s: DocumentData) => s?.period === p);
            if (pSlot && Number.isInteger(pSlot.end) && sc.minute >= pSlot.end) {
              fail("denied", `Period P${p} has already ended for ${c.date}.`);
            }
          }
        }
        const requestedClassIds = new Set<string>([
          ...(c.classId ? [c.classId] : []),
          ...(c.periodClasses ? Object.values(c.periodClasses) : []),
        ]);
        const [tt, ...classSnaps] = await Promise.all([
          tx.get(db.collection("users").doc(uid).collection("teacherTimetableSync").doc("current")),
          ...[...requestedClassIds].map(cid => tx.get(db.collection("users").doc(uid).collection("classes").doc(cid))),
        ]);
        const classesById = new Map<string, DocumentData | undefined>();
        [...requestedClassIds].forEach((cid, i) => classesById.set(cid, classSnaps[i].data()));
        assertLesson(classesById,tt.data(),config!,uid,c);
        const uniqueClasses = [...requestedClassIds];
        const compatClassId = uniqueClasses.length === 1
          ? uniqueClasses[0]
          : (c.periodClasses ? c.periodClasses[String(c.periods[0])] ?? uniqueClasses[0] : undefined) ?? "no-class";
        booking = {id:bookingId,teacherId:uid,
          classId:compatClassId,
          ...(c.periodClasses ? {periodClasses:c.periodClasses} : {}),
          date:c.date,periods:c.periods,quantities:c.quantities,status:"reserved"};
      } else {
        const existing = bookingSnap.data() as Booking|undefined;
        if (!existing || existing.teacherId !== uid) fail("denied","Booking is not yours.");
        if (existing.status !== "reserved" && existing.status !== "cancelled")
          fail("conflict","Only uncollected reservations can be cancelled.");
        booking = {...existing,status:"cancelled"};
      }
      // Read every slot before writing any, so a failed period aborts the entire operation.
      const refs = booking.periods.map(p => ledger(booking.date,p));
      const snapshots = await Promise.all(refs.map(ref => tx.get(ref)));
      const next = snapshots.map((snap,i) => {
        const state = physicalSlot(snap.data(),booking.date,booking.periods[i]);
        if (c.action === "cancel") return cancelEquipmentInSlot(state,actor,bookingId);
        if (Object.keys(state.bookings).length >= 200) fail("conflict","Pilot ledger limit reached.");
        return reserveEquipmentInSlot(state,actor,{id:bookingId,classId:booking.classId,
          quantities:booking.quantities}).state;
      });
      next.forEach((state,i) => tx.set(refs[i],{...state,schemaVersion:1}));
      tx.set(bookingRef,booking);
      tx.create(receipt,{teacherId:uid,digest,bookingId,action:c.action,at:FieldValue.serverTimestamp()});
      tx.create(root.collection("equipmentPilotEvents").doc(opKey),
        {teacherId:uid,bookingId,action:c.action,at:FieldValue.serverTimestamp()});
      return {booking,replayed:false};
    });
}
