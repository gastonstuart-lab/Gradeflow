// Local Flutter web review transport. Never imported by a Functions entry point.
import { createServer } from 'node:http';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { isolatedEquipmentPilot, PILOT_PROJECT } from '../lib/equipment_pilot_transactions.js';
import { seedTeachers } from './equipment_pilot_fixtures.mjs';

const origin = 'http://127.0.0.1:7357';
const app = initializeApp({projectId: PILOT_PROJECT});
// Trusted, fixed lesson clock for this synthetic 10 December review fixture.
// Audit/collection/return timestamps remain Firestore server commit timestamps.
const transact = isolatedEquipmentPilot(app,()=>new Date('2026-12-10T08:15:00Z'));
await seedTeachers(app);
// Separate, server-owned synthetic administrator grant; no teacher booking grant.
await getAuth(app).createUser({uid:'equipment-admin',email:'equipment-admin@example.invalid',password:'SyntheticOnly123!'});
const db=getFirestore(app);
// A second independently linked class demonstrates that the pilot does not
// invent a class from the selected teacher's identifier.
await db.doc('users/teacher-b/classes/class-teacher-b-second').set({
  teacherId:'teacher-b',classId:'class-teacher-b-second',className:'Science B',subject:'Science'});
const timetableRef=db.doc('users/teacher-b/teacherTimetableSync/current');
const timetable=(await timetableRef.get()).data();
await timetableRef.update({versions:timetable.versions.map(v=>({...v,lessons:v.lessons.map(l=>
  l.start===540?{...l,classId:'class-teacher-b-second'}:l)}))});
await db.doc('communicationAccess/equipment-admin').set({active:true,schoolKey:'demo-school',role:'admin'});
await db.doc('schools/demo-school/equipmentPilotAdminGrants/equipment-admin').set({active:true,adminId:'equipment-admin'});
// This isolated browser fixture has a physically confirmed label for its quarantined item.
const cfg=db.doc('schools/demo-school/equipmentPilot/config');
const inventory=(await cfg.get()).data().inventory;
await cfg.update({inventory:inventory.map(i=>i.id==='IPAD-02'?{...i,slot:'A02'}:i)});

createServer(async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  if (req.headers.host !== '127.0.0.1:7358' || req.headers.origin !== origin ||
      req.url !== '/booking') return res.writeHead(403).end();
  res.setHeader('Access-Control-Allow-Origin', origin);
  res.setHeader('Access-Control-Allow-Headers', 'content-type, authorization');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  if (req.method === 'OPTIONS') return res.writeHead(204).end();
  if (req.method !== 'POST') return res.writeHead(405).end();
  res.setHeader('Content-Type', 'application/json');
  try {
    let body = '';
    for await (const chunk of req) {
      body += chunk;
      if (body.length > 8192) return res.writeHead(413).end();
    }
    const token = /^Bearer (\S+)$/.exec(req.headers.authorization ?? '')?.[1];
    res.end(JSON.stringify(await transact(token, JSON.parse(body))));
  } catch (error) {
    const known = ['capacity','denied','invalid','conflict'].includes(error.code);
    res.writeHead(known ? 400 : 503).end(JSON.stringify({
      code: known ? error.code : 'unconfirmed',
      message: known ? error.message : 'Booking service unavailable.'
    }));
  }
}).listen(7358, '127.0.0.1');
