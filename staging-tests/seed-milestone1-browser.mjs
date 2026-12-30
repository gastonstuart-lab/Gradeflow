// Seeds 100% fictional accounts & records into LOCAL Firebase Emulators ONLY
// (`demo-gradeflow-v2-staging`) for Milestone 1 multi-session browser verification.
// Zero npm dependencies — uses native Node 22 fetch against loopback emulators.

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const AUTH_HOST = 'http://127.0.0.1:9099';
const FS_BASE = `http://127.0.0.1:8180/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const SCHOOL = 'demo-school-m1';

const now = new Date();
const nowIso = now.toISOString();
const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
const dayIdx = (now.getDay() + 6) % 7; // 0=Mon..6=Sun
const activeWeekday = dayIdx <= 4 ? dayIdx : 0;

async function createAuthUser(email, password) {
  const res = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const data = await res.json();
  if (!res.ok) {
    if (data?.error?.message === 'EMAIL_EXISTS') {
      const signIn = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      });
      const sd = await signIn.json();
      if (!signIn.ok) throw new Error(`Auth signIn failed for ${email}: ${JSON.stringify(sd)}`);
      return sd.localId;
    }
    throw new Error(`Auth signUp failed for ${email}: ${JSON.stringify(data)}`);
  }
  return data.localId;
}

const val = (v) => {
  if (v === null || v === undefined) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'object' && v.__ts) return { timestampValue: v.__ts };
  if (typeof v === 'object') return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, val(x)])) } };
  return { stringValue: String(v) };
};

async function ownerPatch(path, obj) {
  const res = await fetch(`${FS_BASE}/${path}`, {
    method: 'PATCH',
    headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields: Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, val(v)])) }),
  });
  if (!res.ok) throw new Error(`PATCH ${path} failed: ${await res.text()}`);
}

const accounts = [
  { key: 'office', email: 'm1-office@example.invalid', pass: 'FakePass-M1!', name: 'Alex Chen', role: 'admin', audiences: ['all-staff', 'attendance-office'], publish: ['all-staff'], dept: 'Academic Affairs' },
  { key: 'teacherA', email: 'm1-teacher-a@example.invalid', pass: 'FakePass-M1!', name: 'Claire Lin', role: 'teacher', audiences: ['all-staff', 'science-dept', 'class-j2a'], publish: [], dept: 'Science' },
  { key: 'colleagueB', email: 'm1-colleague-b@example.invalid', pass: 'FakePass-M1!', name: 'Sam Wu', role: 'teacher', audiences: ['all-staff', 'science-dept'], publish: [], dept: 'Science' },
  { key: 'teacherC', email: 'm1-teacher-c@example.invalid', pass: 'FakePass-M1!', name: 'Kai Sato', role: 'teacher', audiences: ['all-staff', 'math-dept'], publish: [], dept: 'Math' },
];

const uids = {};
for (const acc of accounts) {
  uids[acc.key] = await createAuthUser(acc.email, acc.pass);
}

for (const acc of accounts) {
  const uid = uids[acc.key];
  await ownerPatch(`communicationAccess/${uid}`, {
    active: true,
    schoolKey: SCHOOL,
    displayName: acc.name,
    role: acc.role,
    audienceIds: acc.audiences,
    canPublishAudiences: acc.publish,
  });
  await ownerPatch(`schools/${SCHOOL}/staffDirectory/${uid}`, {
    uid,
    schoolKey: SCHOOL,
    displayName: acc.name,
    role: acc.role,
    department: acc.dept,
    active: true,
  });
}

// Fictional class & students for Teacher A
await ownerPatch(`users/${uids.teacherA}/classes/j2a-sci`, {
  classId: 'j2a-sci',
  className: 'J2A Science',
  subject: 'Science',
  schoolYear: '2026-2027',
  term: 'S1',
  teacherId: uids.teacherA,
  createdAt: nowIso,
  updatedAt: nowIso,
  isArchived: false,
});
await ownerPatch(`users/${uids.teacherA}/classes/j2a-sci/students/stu-01`, {
  studentId: 'stu-01',
  classId: 'j2a-sci',
  chineseName: '林美雅',
  englishFirstName: 'Maya',
  englishLastName: 'Lin',
  seatNo: '1',
  createdAt: nowIso,
  updatedAt: nowIso,
});
await ownerPatch(`users/${uids.teacherA}/classes/j2a-sci/students/stu-02`, {
  studentId: 'stu-02',
  classId: 'j2a-sci',
  chineseName: '吳宇軒',
  englishFirstName: 'Ethan',
  englishLastName: 'Wu',
  seatNo: '2',
  createdAt: nowIso,
  updatedAt: nowIso,
});

// Published school calendar (visible in Admin My Workspace + Teacher Planner & Home)
await ownerPatch(`schools/${SCHOOL}/publishedCalendar/current`, {
  schoolKey: SCHOOL,
  sourceFileName: '2026-27_School_Calendar_Fictional.xlsx',
  publishedByName: 'Alex Chen',
  publishedAt: { __ts: nowIso },
  events: [
    { title: 'Science Department Review Day', startIso: todayIso, endIso: todayIso, layer: 'school' },
    { title: 'Midterm Assessment Week', startIso: '2027-01-11', endIso: '2027-01-15', layer: 'school' },
  ],
});

// Published master timetable with 8 teachers (>6 to verify no .take(6) cap!)
const teachers = ['Claire Lin', 'Sam Wu', 'Kai Sato', 'Grace Huang', 'Ben Ho', 'Nina Park', 'Owen Tsai', 'Ivy Chang'];
const lessons = [
  { teacherName: 'Claire Lin', dayOfWeek: activeWeekday, period: 'P6', subject: 'Science', classLabel: 'J2A', room: 'Lab 207' },
  { teacherName: 'Claire Lin', dayOfWeek: activeWeekday, period: 'P7', subject: 'Science', classLabel: 'J2A', room: 'Lab 207' },
  { teacherName: 'Kai Sato', dayOfWeek: activeWeekday, period: 'P7', subject: 'Math', classLabel: 'J1B', room: '302' },
  { teacherName: 'Grace Huang', dayOfWeek: activeWeekday, period: 'P2', subject: 'English', classLabel: 'J1A', room: '201' },
  { teacherName: 'Ben Ho', dayOfWeek: activeWeekday, period: 'P3', subject: 'History', classLabel: 'J3A', room: '405' },
  { teacherName: 'Nina Park', dayOfWeek: activeWeekday, period: 'P4', subject: 'Art', classLabel: 'J2B', room: 'Studio 1' },
  { teacherName: 'Owen Tsai', dayOfWeek: activeWeekday, period: 'P5', subject: 'PE', classLabel: 'J1C', room: 'Gym' },
  { teacherName: 'Ivy Chang', dayOfWeek: activeWeekday, period: 'P1', subject: 'Chinese', classLabel: 'J2C', room: '204' },
];
await ownerPatch(`schools/${SCHOOL}/publishedTimetable/current`, {
  schoolKey: SCHOOL,
  semesterLabel: '2026-27 Semester 1',
  sourceFileName: 'Master_Timetable_Fictional.xlsx',
  publishedByName: 'Alex Chen',
  publishedAt: { __ts: nowIso },
  teachers,
  lessons,
  warnings: [],
});

// Unassigned cover request (so School Today, Office Inbox, and Academic Affairs all show a live gap)
const coverKey = `j2a-sci__${todayIso}__P7`;
await ownerPatch(`schools/${SCHOOL}/coverRequests/${coverKey}`, {
  schoolKey: SCHOOL,
  classId: 'j2a-sci',
  className: 'J2A Science',
  dateIso: todayIso,
  period: 'P7',
  roomLabel: 'Lab 207',
  requestedByUid: uids.teacherA,
  requestedByName: 'Claire Lin',
  reason: 'Department workshop',
  handoverSummary: 'Finish Ch. 4 review sheet pp. 42-43',
  lessonGoal: 'Complete Ch. 4 review questions 1-6',
  booksAndMaterials: 'Workbook pp. 42-43',
  essentialNotes: 'Lab stools on benches after lesson.',
  seatingSnapshot: [
    { seatNo: '1', studentName: 'Maya Lin', studentCode: 'stu-01', row: 0, col: 0 },
    { seatNo: '2', studentName: 'Ethan Wu', studentCode: 'stu-02', row: 0, col: 1 },
  ],
  status: 'unassigned',
  revision: 1,
  createdAt: { __ts: nowIso },
  updatedAt: { __ts: nowIso },
});

// Active school notice
await ownerPatch(`schools/${SCHOOL}/notices/notice-m1-1`, {
  schoolKey: SCHOOL,
  audienceId: 'all-staff',
  title: 'Term 1 Assessment Submission Timeline',
  body: 'Please verify final assessment columns before Friday.',
  publishedByUid: uids.office,
  publishedByName: 'Alex Chen',
  version: 1,
  status: 'active',
  requiresAck: true,
  createdAt: { __ts: nowIso },
  updatedAt: { __ts: nowIso },
});

// Open attendance report (logged by Colleague B for Teacher A's covered lesson!)
const attKey = `j2a-sci__${todayIso}__P7__stu-01`;
await ownerPatch(`schools/${SCHOOL}/attendanceRecords/${attKey}`, {
  schoolKey: SCHOOL,
  classId: 'j2a-sci',
  className: 'J2A Science',
  dateIso: todayIso,
  period: 'P7',
  studentCode: 'stu-01',
  studentDisplayName: 'Maya Lin',
  status: 'late',
  reportedByUid: uids.colleagueB,
  reportedByName: 'Sam Wu',
  classTeacherUid: uids.teacherA,
  coverRequestKey: coverKey,
  revision: 1,
  followUpStatus: 'open',
  updatedAt: { __ts: nowIso },
});

// Canonical shared PDF metadata (Milestone 3 Knowledge Hub Shared Folder)
await ownerPatch(`schools/${SCHOOL}/sharedDocuments/doc-m3-handbook`, {
  schoolKey: SCHOOL,
  docId: 'doc-m3-handbook',
  displayTitle: 'Term 1 Lab Safety Handbook',
  title: 'Term 1 Lab Safety Handbook',
  rawFileName: 'lab-safety-handbook.pdf',
  fileName: 'lab-safety-handbook.pdf',
  summaryText: 'Updated safety guidelines for Science labs.',
  summary: 'Updated safety guidelines for Science labs.',
  versionLabel: 'v1',
  pageCount: 2,
  audienceIds: ['all-staff'],
  spaceIds: [],
  classIds: [],
  uploadedByUid: uids.office,
  uploadedByName: 'Alex Chen',
  storagePath: `schools/${SCHOOL}/sharedDocuments/doc-m3-handbook/lab-safety-handbook.pdf`,
  fileSizeBytes: 24576,
  updatedAt: { __ts: nowIso },
});

console.log(JSON.stringify({ ok: true, school: SCHOOL, todayIso, coverKey, attKey, uids }));
