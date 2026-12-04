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
const teacher=await user('claire'), office=await user('grace'), mei=await user('mei'), school=`browser-review-${Date.now()}`;
for(const [u,name,role] of [[teacher,'Claire Synthetic','teacher'],[office,'Grace Synthetic Office','admin']]){
  await set(`communicationAccess/${u.uid}`,{active:true,schoolKey:school,role,displayName:name,audienceIds:['all-staff','science-dept','class-7b'],canPublishAudiences:role==='admin'?['all-staff']:[]});
  await set(`schools/${school}/staffDirectory/${u.uid}`,{uid:u.uid,schoolKey:school,displayName:name,roleLabel:role==='admin'?'Administration Office':'Teacher',active:true});
}
await set(`communicationAccess/${mei.uid}`,{active:true,schoolKey:school,role:'teacher',displayName:'Mei Synthetic',audienceIds:['all-staff','math-dept'],canPublishAudiences:[]});
await set(`schools/${school}/staffDirectory/${mei.uid}`,{uid:mei.uid,schoolKey:school,displayName:'Mei Synthetic',roleLabel:'Teacher',active:true});
const now=new Date().toISOString();
await set(`users/${teacher.uid}/classes/review-science`,{classId:'review-science',className:'Synthetic Science 7B',subject:'Science',schoolYear:'2026-2027',term:'Fall',teacherId:teacher.uid,createdAt:now,updatedAt:now,isArchived:false});
await set(`users/${teacher.uid}/classes/review-science/students/review-student`,{studentId:'review-student',classId:'review-science',chineseName:'測試學生',englishFirstName:'Fictional',englishLastName:'Pupil',seatNo:'1',createdAt:now,updatedAt:now});
await set(`schools/${school}/staffSpaces/science`,{schoolKey:school,audienceId:'science-dept',kind:'department',name:'Science Department',audienceSummary:'Science Department staff',description:'Synthetic review',lastMessagePreview:''});
await set(`schools/${school}/staffSpaces/class-7b`,{schoolKey:school,audienceId:'class-7b',kind:'classSpace',classId:'review-science',name:'Grade 7B Staff',audienceSummary:'Grade 7B teaching staff',description:'Synthetic class coordination',lastMessagePreview:''});
// A real one-page PDF generated without new libraries.
const parts=['%PDF-1.4\n'], offsets=[0];
for(const text of ['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length 55 >>\nstream\nBT /F1 14 Tf 20 100 Td (Synthetic staff PDF) Tj ET\nendstream']){offsets.push(Buffer.byteLength(parts.join('')));parts.push(`${offsets.length-1} 0 obj\n${text}\nendobj\n`);}
const xref=Buffer.byteLength(parts.join(''));parts.push(`xref\n0 6\n0000000000 65535 f \n${offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')}trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
const pdf=Buffer.from(parts.join('')), object=`schools/${school}/sharedDocuments/review-pdf/review.pdf`;
expect((await fetch(`http://127.0.0.1:9199/v0/b/${project}.appspot.com/o?uploadType=media&name=${encodeURIComponent(object)}`,{method:'POST',headers:{Authorization:'Bearer owner','Content-Type':'application/pdf'},body:pdf})).status).toBe(200);
await set(`schools/${school}/sharedDocuments/review-pdf`,{schoolKey:school,displayTitle:'Synthetic staff PDF',rawFileName:'review.pdf',fileName:'review.pdf',storagePath:object,audienceIds:['science-dept'],spaceIds:['science'],classIds:['review-science'],versionLabel:'v1',updatedAt:now,summaryText:'Synthetic review only',pageCount:1});
const browser=await chromium.launch({channel:'chrome',headless:true});
const contexts=[], pages=[],cloud=[],errors=[],consoleErrors=[];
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
    page.on('console',msg=>{if(msg.type()==='error')consoleErrors.push(label+': '+msg.text().slice(0,800));});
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
  const bodyNode=(page,marker)=>page.locator('[flt-semantics-identifier="comm-message-body"]').filter({hasText:marker}).or(page.locator('[flt-semantics-identifier="comm-message-body"][aria-label='+JSON.stringify(marker)+']'));
  const threadId=(a,b)=>'dm__'+[a,b].sort().join('__');
  const primaryId=threadId(teacher.uid,office.uid);
  const tile=(page,id)=>page.locator(`[flt-semantics-identifier="comm-thread:${id}"]`);
  const shot=async(page,name)=>page.screenshot({path:new URL(name+'.png',output).pathname.replace(/^\/([A-Z]:)/,'$1')});
  const type=async(field,text)=>{await field.click();await field.press('ControlOrMeta+A');if(text)await field.pressSequentially(text,{delay:25});else await field.press('Backspace');await expect(field).toHaveValue(text);};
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
  if(process.env.COMM_REVIEW_EXTENDED==='true'){
    await o.goto(origin+'/communication?tab=messages');
    await Promise.all([t.getByRole('button',{name:'New 1:1',exact:true}).click(),o.getByRole('button',{name:'New 1:1',exact:true}).click()]);
    await Promise.all([text(t,'Grace Synthetic Office').click(),text(o,'Claire Synthetic').click()]);
    await expect(t.getByRole('button',{name:'Send to Grace Synthetic Office',exact:true})).toBeVisible({timeout:15000});
    await expect(o.getByRole('button',{name:'Send to Claire Synthetic',exact:true})).toBeVisible({timeout:15000});
    const firstThreads=await (await fetch(`${base}/schools/${school}/directThreads`,{headers:{Authorization:'Bearer owner'}})).json();
    expect(firstThreads.documents).toHaveLength(1);
    console.log('PASS simultaneous first conversation creation resolves to one thread');
  }else{
  await t.getByRole('button',{name:'New 1:1',exact:true}).click({timeout:30000});
  await text(t,'Grace Synthetic Office').click();
  }
  await type(t.getByRole('textbox').last(),'Synthetic independent account message');
  await t.getByRole('button',{name:'Send to Grace Synthetic Office',exact:true}).click();
  await expect(bodyNode(t,'Synthetic independent account message')).toBeVisible({timeout:15000});
  await o.goto(origin+'/communication?tab=messages');
  await tile(o,primaryId).click({timeout:30000});
  await expect(bodyNode(o,'Synthetic independent account message')).toBeVisible({timeout:15000});
  await t.reload();
  await tile(t,primaryId).click({timeout:30000});
  await expect(bodyNode(t,'Synthetic independent account message')).toBeVisible({timeout:15000});
  await expect(text(t,/Signed in: Claire Synthetic/)).toBeVisible();
  await shot(t,'teacher-messages');
  console.log('PASS real first conversation and cross-context message delivery');
  if(process.env.COMM_REVIEW_EXTENDED==='true'){
    await expect(bodyNode(t,'Synthetic independent account message')).toBeVisible();
    await expect(bodyNode(o,'Synthetic independent account message')).toBeVisible();
    await type(o.getByRole('textbox').last(),'Synthetic Office direct reply');
    await o.getByRole('button',{name:'Send to Claire Synthetic',exact:true}).click();
    await expect(bodyNode(t,'Synthetic Office direct reply')).toBeVisible({timeout:15000});
    await expect(bodyNode(o,'Synthetic Office direct reply')).toBeVisible({timeout:15000});
    await expect(tile(t,primaryId).getByText('1 new')).toBeVisible();
    await tile(t,primaryId).click();
    await expect(tile(t,primaryId).getByText('1 new')).toHaveCount(0,{timeout:15000});
    console.log('PASS direct reply bodies and unread/read indicator');

    await type(t.getByRole('textbox').last(),'Private draft retained across tabs');
    await t.getByText('Notices',{exact:true}).first().click();
    await t.getByText('Messages',{exact:true}).first().click();
    await t.getByRole('textbox').last().click();
    await expect(t.getByRole('textbox').last()).toHaveValue('Private draft retained across tabs');
    await type(t.getByRole('textbox').last(),'');
    console.log('PASS draft survives tab navigation');

    // An offline transaction must fail honestly and reuse its original ID on Retry.
    await t.context().setOffline(true);
    await type(t.getByRole('textbox').last(),'Synthetic offline retry body');
    await t.getByRole('button',{name:'Send to Grace Synthetic Office',exact:true}).click();
    await t.getByRole('button',{name:'Retry',exact:true}).waitFor({timeout:45000});
    await t.context().setOffline(false);
    await t.getByRole('button',{name:'Retry',exact:true}).click();
    await expect(bodyNode(t,'Synthetic offline retry body')).toBeVisible({timeout:30000});
    await expect(bodyNode(o,'Synthetic offline retry body')).toBeVisible({timeout:30000});
    const messages=async(parent)=>{const r=await fetch(`${base}/schools/${school}/${parent}/messages`,{headers:{Authorization:'Bearer owner'}});return (await r.json()).documents??[];};
    expect((await messages(`directThreads/${primaryId}`)).filter(d=>d.fields.body.stringValue==='Synthetic offline retry body')).toHaveLength(1);
    console.log('PASS offline failure, explicit retry and one durable message');

    // Lose the Commit response only after the emulator has accepted the write.
    let dropped=false;
    const commitPattern=/\/documents:commit(?:\?|$)/;
    const loseAck=async route=>{if(!dropped&&(route.request().postData()??'').includes('Synthetic lost acknowledgement')){
      const upstream=await route.fetch();expect(upstream.status()).toBe(200);dropped=true;await route.abort('failed');
    }else await route.continue();};
    await t.context().route(commitPattern,loseAck);
    await type(t.getByRole('textbox').last(),'Synthetic lost acknowledgement');
    await t.getByRole('button',{name:'Send to Grace Synthetic Office',exact:true}).click();
    await expect(bodyNode(o,'Synthetic lost acknowledgement')).toBeVisible({timeout:30000});
    await expect.poll(()=>dropped,{timeout:15000}).toBe(true);
    await expect(t.getByText('Sending…',{exact:true})).toHaveCount(0,{timeout:30000});
    await t.context().unroute(commitPattern,loseAck);
    expect((await messages(`directThreads/${primaryId}`)).filter(d=>d.fields.body.stringValue==='Synthetic lost acknowledgement')).toHaveLength(1);
    const meta=await (await fetch(`${base}/schools/${school}/directThreads/${primaryId}`,{headers:{Authorization:'Bearer owner'}})).json();
    expect(meta.fields.lastMessagePreview.stringValue).toBe('Synthetic lost acknowledgement');
    console.log('PASS lost commit acknowledgement retry keeps one body and consistent preview');

    await t.getByRole('button',{name:'New 1:1',exact:true}).click();
    await text(t,'Mei Synthetic').click();
    await type(t.getByRole('textbox').last(),'Other private conversation');
    await t.getByRole('button',{name:'Send to Mei Synthetic',exact:true}).click();
    await expect(bodyNode(t,'Other private conversation')).toBeVisible({timeout:15000});
    const otherId=threadId(teacher.uid,mei.uid);
    for(let i=0;i<3;i++){await tile(t,primaryId).click();await tile(t,otherId).click();}
    await expect(bodyNode(t,'Other private conversation')).toBeVisible();
    await expect(bodyNode(t,'Synthetic Office direct reply')).toHaveCount(0);
    await tile(t,primaryId).click();
    await expect(bodyNode(t,'Synthetic Office direct reply')).toBeVisible({timeout:15000});
    await expect(bodyNode(t,'Other private conversation')).toHaveCount(0);
    console.log('PASS rapid thread switching keeps bodies in their conversation');

    for(const [id,marker] of [['science','Synthetic department coordination'],['class-7b','Synthetic class coordination']]){
      await t.locator(`[flt-semantics-identifier="comm-space:${id}"]`).click();
      await type(t.getByRole('textbox').last(),marker);
      await t.getByRole('button',{name:/^Post to /}).click();
      await o.locator(`[flt-semantics-identifier="comm-space:${id}"]`).click();
      await expect(bodyNode(t,marker)).toBeVisible({timeout:15000});
      await expect(bodyNode(o,marker)).toBeVisible({timeout:15000});
      expect((await messages(`staffSpaces/${id}`)).filter(d=>d.fields.body.stringValue===marker)).toHaveLength(1);
    }
    await shot(t,'integrated-class-staff-conversation');
    console.log('PASS department and class staff live conversations');
  }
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
  if(process.env.COMM_REVIEW_EXTENDED==='true'){
    const tokenFor=async account=>{const r=await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:account.email,password:account.password,returnSecureToken:true})});expect(r.status).toBe(200);return (await r.json()).idToken;};
    const meiToken=await tokenFor(mei);
    for(const path of [`schools/${school}/directThreads/${primaryId}`,`schools/${school}/staffSpaces/class-7b`,`schools/${school}/sharedDocuments/review-pdf`,`users/${teacher.uid}/privateAttendanceNotes`]){
      expect((await fetch(`${base}/${path}`,{headers:{Authorization:'Bearer '+meiToken}})).status).toBe(403);
    }
    const switchAccount=async account=>{
      await t.goto(origin+'/os/home');
      await text(t,/Account and settings/).click({timeout:15000});
      await t.getByText('Leave this teacher account safely').click();
      await t.getByRole('button',{name:'Sign out',exact:true}).click();
      const email=t.getByRole('textbox',{name:'Email'}).first(),password=t.getByRole('textbox',{name:'Password'}).first();
      await email.waitFor({timeout:15000});await type(email,account.email);await type(password,account.password);
      await t.getByRole('button',{name:/^Sign in$/i}).first().click();
      await expect(t).toHaveURL(/\/os\/home/,{timeout:30000});
      await t.goto(origin+'/communication?tab=messages');
    };
    await switchAccount(mei);
    await expect(t.getByText('Signed in: Mei Synthetic')).toBeVisible({timeout:15000});
    await expect(bodyNode(t,'Synthetic Office direct reply')).toHaveCount(0);
    await expect(tile(t,primaryId)).toHaveCount(0);
    await expect(t.getByText('PRIVATE SENTINEL')).toHaveCount(0);
    await expect(t.locator('[flt-semantics-identifier="comm-space:class-7b"]')).toHaveCount(0);
    await shot(t,'account-switch-isolation');
    await switchAccount(teacher);
    await expect(t.getByText('Signed in: Claire Synthetic')).toBeVisible({timeout:15000});
    await tile(t,primaryId).click();
    await expect(bodyNode(t,'Synthetic Office direct reply')).toBeVisible({timeout:15000});
    await t.goto(origin+'/communication?tab=documents');
    await t.getByRole('button',{name:'Open PDF',exact:true}).waitFor({timeout:15000});
    console.log('PASS real sign-out/account switching, confidentiality and scoped server denial');
  }
  await set(`communicationAccess/${teacher.uid}`,{active:false,schoolKey:school,role:'teacher',displayName:'Claire Synthetic',audienceIds:['all-staff','science-dept','class-7b'],canPublishAudiences:[]});
  await t.getByRole('button',{name:'Open PDF',exact:true}).click();
  await expect(t.getByText('Access denied or revoked for this PDF. Re-check your school staff provisioning.')).toBeVisible({timeout:30000});
  await expect(t.locator('iframe[src^="blob:"]')).toHaveCount(0);
  await shot(t,'teacher-revoked-pdf');
  console.log('PASS reopened PDF denied after revocation');
  if(process.env.COMM_REVIEW_EXTENDED==='true'){
    await t.goto(origin+'/communication?tab=messages&threadId='+primaryId);
    await expect(t.getByText('Access unavailable',{exact:true})).toBeVisible({timeout:15000});
    await expect(bodyNode(t,'Synthetic Office direct reply')).toHaveCount(0);
    await expect(tile(t,primaryId)).toHaveCount(0);
    console.log('PASS revoked saved conversation link exposes no private pane or thread');
  }
  expect(cloud).toEqual([]);expect(errors).toEqual([]);
  expect(consoleErrors.filter(e=>/DartError|Unhandled|Uncaught|EXCEPTION CAUGHT/i.test(e))).toEqual([]);
  console.log('INDEPENDENT_CONTEXTS',contexts.length,'CLOUD_REQUESTS',cloud.length,'PAGE_ERRORS',errors);
  console.log('CONSOLE_ERRORS',JSON.stringify(consoleErrors));
}catch(err){console.log('PAGE_ERRORS',JSON.stringify(errors));for(let i=0;i<pages.length;i++){console.log('FAILURE PAGE',i,(await pages[i].locator('body').innerText()).slice(-9000));await pages[i].screenshot({path:new URL('failure-'+i+'.png',output).pathname.replace(/^\/([A-Z]:)/,'$1')});}throw err;}finally{await browser.close();}
