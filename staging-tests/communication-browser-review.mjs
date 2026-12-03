// Synthetic loopback-only integrated application review. No cloud access.
import {chromium, expect} from '@playwright/test';
import {mkdir, readFile} from 'node:fs/promises';
const origin=process.env.COMM_REVIEW_ORIGIN ?? 'http://127.0.0.1:7358', project='demo-gradeflow-v2-staging';
if(new URL(origin).protocol!=='http:'||!['127.0.0.1','localhost'].includes(new URL(origin).hostname))throw new Error('Review requires a loopback HTTP application');
const base=`http://127.0.0.1:8180/v1/projects/${project}/databases/(default)/documents`;
const output=new URL('../../browser-review/',import.meta.url);
await mkdir(output,{recursive:true});
function value(v){if(Array.isArray(v))return {arrayValue:{values:v.map(value)}};if(typeof v==='boolean')return {booleanValue:v};if(typeof v==='number')return {integerValue:String(v)};return {stringValue:String(v)};}
async function set(path,data){const r=await fetch(`${base}/${path}`,{method:'PATCH',headers:{Authorization:'Bearer owner','Content-Type':'application/json'},body:JSON.stringify({fields:Object.fromEntries(Object.entries(data).map(([k,v])=>[k,value(v)]))})});expect(r.status).toBe(200);}
async function user(name){const email=`${name}.${Date.now()}@example.invalid`,password='SyntheticPassword!123';const r=await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true})});const j=await r.json();expect(r.status).toBe(200);return {uid:j.localId,email,password};}
const teacher=await user('claire'), office=await user('grace'), school=`browser-review-${Date.now()}`;
for(const [u,name,role] of [[teacher,'Claire Synthetic','teacher'],[office,'Grace Synthetic Office','admin']]){
  await set(`communicationAccess/${u.uid}`,{active:true,schoolKey:school,role,displayName:name,audienceIds:['all-staff','science-dept','class-7b'],canPublishAudiences:role==='admin'?['all-staff']:[]});
  await set(`schools/${school}/staffDirectory/${u.uid}`,{uid:u.uid,schoolKey:school,displayName:name,roleLabel:role,active:true});
}
const now=new Date().toISOString();
await set(`users/${teacher.uid}/classes/review-science`,{classId:'review-science',className:'Synthetic Science 7B',subject:'Science',schoolYear:'2026-2027',term:'Fall',teacherId:teacher.uid,createdAt:now,updatedAt:now,isArchived:false});
await set(`users/${teacher.uid}/classes/review-science/students/review-student`,{studentId:'review-student',classId:'review-science',chineseName:'測試學生',englishFirstName:'Fictional',englishLastName:'Pupil',seatNo:'1',createdAt:now,updatedAt:now});
await set(`schools/${school}/staffSpaces/science`,{schoolKey:school,audienceId:'science-dept',kind:'department',name:'Science Department',description:'Synthetic review',lastMessagePreview:''});
// A real one-page PDF generated without new libraries.
const parts=['%PDF-1.4\n'], offsets=[0];
for(const text of ['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length 55 >>\nstream\nBT /F1 14 Tf 20 100 Td (Synthetic staff PDF) Tj ET\nendstream']){offsets.push(Buffer.byteLength(parts.join('')));parts.push(`${offsets.length-1} 0 obj\n${text}\nendobj\n`);}
const xref=Buffer.byteLength(parts.join(''));parts.push(`xref\n0 6\n0000000000 65535 f \n${offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')}trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
const pdf=Buffer.from(parts.join('')), object=`schools/${school}/sharedDocuments/review-pdf/review.pdf`;
expect((await fetch(`http://127.0.0.1:9199/v0/b/${project}.appspot.com/o?uploadType=media&name=${encodeURIComponent(object)}`,{method:'POST',headers:{Authorization:'Bearer owner','Content-Type':'application/pdf'},body:pdf})).status).toBe(200);
await set(`schools/${school}/sharedDocuments/review-pdf`,{schoolKey:school,displayTitle:'Synthetic staff PDF',rawFileName:'review.pdf',fileName:'review.pdf',storagePath:object,audienceIds:['science-dept'],spaceIds:['science'],classIds:['review-science'],versionLabel:'v1',updatedAt:now,summaryText:'Synthetic review only',pageCount:1});
const browser=await chromium.launch({channel:'chrome',headless:true});
const contexts=[], pages=[],cloud=[],errors=[];
try{
  for(const [u,label] of [[teacher,'teacher'],[office,'office']]){
    const context=await browser.newContext({viewport:{width:1440,height:900}});contexts.push(context);
    await context.route('**/*',async route=>{
      const url=new URL(route.request().url());
      if(['identitytoolkit.googleapis.com','securetoken.googleapis.com','firestore.googleapis.com','storage.googleapis.com','firebasestorage.googleapis.com'].includes(url.hostname)||url.hostname.endsWith('.cloudfunctions.net')||url.hostname.endsWith('.firebaseio.com')){
        cloud.push(url.origin+url.pathname);await route.abort();
      }else await route.continue();
    });
    const page=await context.newPage();pages.push(page);
    page.on('pageerror',err=>errors.push(label+': '+err.message));
    await page.goto(origin);await page.waitForTimeout(1200);
    const enable=page.getByRole('button',{name:'Enable accessibility'});
    if(await enable.count())await enable.click({force:true}).catch(()=>{});
    const email=page.getByRole('textbox',{name:'Email'}).first(), password=page.getByRole('textbox',{name:'Password'}).first();
    await email.waitFor({timeout:120000});
    for(const [field,text] of [[email,u.email],[password,u.password]]){await field.click();await field.press('ControlOrMeta+A');await field.pressSequentially(text,{delay:25});await expect(field).toHaveValue(text);}
    await page.getByRole('button',{name:/^Sign in$/i}).first().click();await expect(page).toHaveURL(/\/os\/home/,{timeout:45000});
    await page.goto(origin+'/communication?tab=attendance');await page.waitForTimeout(3000);
    await page.screenshot({path:new URL(label+'-initial.png',output).pathname.replace(/^\/([A-Z]:)/,'$1')});
    console.log(label, 'INITIAL', (await page.locator('body').innerText()).slice(-6500));
  }
  const [t,o]=pages;
  const text=(page,label)=>page.getByText(label).or(page.getByLabel(label)).first();
  const shot=async(page,name)=>page.screenshot({path:new URL(name+'.png',output).pathname.replace(/^\/([A-Z]:)/,'$1')});
  const type=async(field,text)=>{await field.click();await field.press('ControlOrMeta+A');await field.pressSequentially(text,{delay:25});await expect(field).toHaveValue(text);};
  const record=async()=>{const r=await fetch(`${base}/schools/${school}/attendanceRecords`,{headers:{Authorization:'Bearer owner'}});return (await r.json()).documents?.[0];};
  await expect(o.getByText('Attendance Office View · Follow-Up Queue')).toBeVisible({timeout:15000});
  console.log('PASS integrated Office deep link');
  if(process.env.COMM_REVIEW_MESSAGE_ONLY!=='true'){
  await t.goto(origin+'/os/class/review-science');
  await t.getByRole('button',{name:'Record attendance',exact:true}).click({timeout:30000});
  await expect(text(t,/Fictional Pupil/)).toBeVisible();
  await t.getByLabel('Absent',{exact:true}).click();
  await expect.poll(async()=>(await record())?.fields.status.stringValue,{timeout:15000}).toBe('absent');
  await t.getByRole('button',{name:'Private teacher note',exact:true}).click();
  await type(t.getByRole('textbox').last(),'PRIVATE SENTINEL');
  await t.getByRole('button',{name:'Save',exact:true}).click();
  const key=(await record()).name.split('/').at(-1);
  await expect.poll(async()=>{const r=await fetch(`${base}/users/${teacher.uid}/privateAttendanceNotes/${key}`,{headers:{Authorization:'Bearer owner'}});return (await r.json()).fields?.note?.stringValue;},{timeout:15000}).toBe('PRIVATE SENTINEL');
  expect(JSON.stringify(await record())).not.toContain('PRIVATE SENTINEL');
  await shot(t,'teacher-attendance-private');
  await t.getByRole('button',{name:'Close',exact:true}).click();
  await expect(text(o,/Fictional Pupil/)).toBeVisible({timeout:15000});
  await expect(o.getByText('PRIVATE SENTINEL')).toHaveCount(0);
  await type(o.getByRole('textbox').last(),'Synthetic office reply');
  await o.getByRole('button',{name:'Send office reply',exact:true}).click();
  await expect(text(o,'Synthetic office reply')).toBeVisible({timeout:15000});
  await o.getByRole('button',{name:'Mark as handled',exact:true}).click();
  await expect(text(o,'STATUS: HANDLED')).toBeVisible({timeout:15000});
  await shot(o,'office-handled');
  console.log('PASS actual teacher write, private note, Office live update, reply and handling');
  await t.getByRole('button',{name:'Record attendance',exact:true}).click();
  await t.getByLabel('Present',{exact:true}).click();
  await expect.poll(async()=>(await record())?.fields.status.stringValue,{timeout:15000}).toBe('present');
  expect((await record()).fields.handledByUid).toBeUndefined();
  expect(Number((await record()).fields.revision.integerValue)).toBe(3);
  await t.getByRole('button',{name:'Close',exact:true}).click();
  await expect(text(o,/Fictional Pupil/)).toHaveCount(0,{timeout:15000});
  console.log('PASS handled absence corrected to present disappears from Office follow-ups');
  }
  await t.goto(origin+'/communication?tab=messages');
  await t.getByRole('button',{name:'New 1:1',exact:true}).click({timeout:30000});
  await text(t,'Grace Synthetic Office').click();
  await type(t.getByRole('textbox').last(),'Synthetic independent account message');
  await t.getByRole('button',{name:'Send to Grace Synthetic Office',exact:true}).click();
  await expect.poll(()=>t.getByText('Synthetic independent account message').count(),{timeout:15000}).toBeGreaterThanOrEqual(2);
  await o.goto(origin+'/communication?tab=messages');
  await expect.poll(()=>o.getByText('Synthetic independent account message').count(),{timeout:30000}).toBeGreaterThanOrEqual(2);
  await t.reload();
  await expect.poll(()=>t.getByText('Synthetic independent account message').count(),{timeout:30000}).toBeGreaterThanOrEqual(2);
  await expect(text(t,/Signed in: Claire Synthetic/)).toBeVisible();
  await shot(t,'teacher-messages');
  console.log('PASS real first conversation and cross-context message delivery');
  await t.goto(origin+'/communication?tab=documents');
  await t.getByRole('button',{name:'Open PDF',exact:true}).waitFor({timeout:30000});
  await t.setViewportSize({width:390,height:844});
  await t.waitForTimeout(400);
  await shot(t,'integrated-phone-documents');
  await t.setViewportSize({width:1280,height:800});
  await t.waitForTimeout(400);
  await shot(t,'integrated-surface-documents');
  await t.setViewportSize({width:1440,height:900});
  await t.waitForTimeout(400);
  await t.getByRole('button',{name:'Open PDF',exact:true}).click({timeout:30000});
  await expect(t.locator('iframe[src^="blob:"]')).toBeVisible({timeout:30000});
  const download=t.waitForEvent('download');
  await t.getByRole('button',{name:/^Download PDF/}).click();
  expect(await readFile(await (await download).path())).toEqual(pdf);
  await shot(t,'teacher-pdf');
  console.log('PASS integrated callable PDF iframe');
  await t.getByRole('button',{name:'Close',exact:true}).click();
  await set(`communicationAccess/${teacher.uid}`,{active:false,schoolKey:school,role:'teacher',displayName:'Claire Synthetic',audienceIds:['all-staff','science-dept','class-7b'],canPublishAudiences:[]});
  await t.getByRole('button',{name:'Open PDF',exact:true}).click();
  await expect(t.getByText('Access denied or revoked for this PDF. Re-check your school staff provisioning.')).toBeVisible({timeout:30000});
  await expect(t.locator('iframe[src^="blob:"]')).toHaveCount(0);
  await shot(t,'teacher-revoked-pdf');
  console.log('PASS reopened PDF denied after revocation');
  expect(cloud).toEqual([]);expect(errors).toEqual([]);
  console.log('INDEPENDENT_CONTEXTS',contexts.length,'CLOUD_REQUESTS',cloud.length,'PAGE_ERRORS',errors);
}catch(err){console.log('PAGE_ERRORS',JSON.stringify(errors));for(let i=0;i<pages.length;i++){console.log('FAILURE PAGE',i,(await pages[i].locator('body').innerText()).slice(-9000));await pages[i].screenshot({path:new URL('failure-'+i+'.png',output).pathname.replace(/^\/([A-Z]:)/,'$1')});}throw err;}finally{await browser.close();}
