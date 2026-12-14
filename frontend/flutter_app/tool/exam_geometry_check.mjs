// Replays a recorded real Vision result; browser checks do not repeat paid calls.
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.RECALLAI_PLAYWRIGHT);
const output = process.env.RECALLAI_REVIEW_DIR;
fs.mkdirSync(output, { recursive: true });
const result = JSON.parse(fs.readFileSync(process.env.RECALLAI_GEOMETRY_RESULT, 'utf8'));
const source = process.env.RECALLAI_GEOMETRY_IMAGE;
const image = 'data:image/png;base64,' + fs.readFileSync(source).toString('base64');
const exam = {id:'cone-demo', title:'Đối chiếu hình nón', source_name:'cone-source.png', warnings:[], questions:[{
  id:'cone-1', number:1, page:1, warnings:[], correct_choice_id:null, answer_source:'none',
  blocks:[{type:'text',text:'Cho hình nón đỉnh O, chiều cao h. Một khối nón có đỉnh là tâm đáy và đáy song song với đáy hình nón đã cho. Tìm chiều cao x để thể tích lớn nhất.'},{type:'image',data:image,alt:'Hình nón gốc'}],
  choices:['h/3','2h/3','h/2','h/4'].map((text,i)=>({id:'ABCD'[i],blocks:[{type:'math',text}]})),
}]};
const errors = [];
const browser = await chromium.launch({channel:'msedge',headless:true});
async function click(page,label,performClick=true) {
  const target = page.getByText(label,{exact:true}).or(page.getByLabel(label,{exact:true})).last();
  for(let i=0;i<45;i++) {
    const box = await target.count() ? await target.boundingBox() : null;
    if(box && box.y>85 && box.y+box.height<page.viewportSize().height-85) break;
    await page.mouse.move(page.viewportSize().width*.75,page.viewportSize().height*.6);
    await page.mouse.wheel(0,box && box.y<85 ? -350 : 350);
    await page.waitForTimeout(80);
  }
  if(performClick) await target.click({timeout:10000});
  await page.waitForTimeout(400);
}
try {
  for(const [name,width,height] of [['desktop',1440,1000],['mobile',390,844]]) {
    let rebuildCalls=0;
    const page=await browser.newPage({viewport:{width,height}});
    page.on('pageerror',e=>errors.push({name,message:e.message}));
    await page.route('**/api/v1/exam-import/extract',r=>r.fulfill({json:exam,headers:{'access-control-allow-origin':'*'}}));
    await page.route('**/api/v1/exam-import/geometry/rebuild',async r=>{
      if(r.request().method()==='POST') {
        rebuildCalls++;
        await new Promise(resolve=>setTimeout(resolve,1000));
      }
      await r.fulfill({json:result,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'POST, OPTIONS','access-control-allow-headers':'content-type'}});
    });
    await page.goto('http://127.0.0.1:3000/#/exam-import');
    await page.locator('flutter-view').waitFor({timeout:60000});
    const placeholder=page.locator('flt-semantics-placeholder');
    if(await placeholder.count()) await placeholder.evaluate(e=>e.click());
    await page.waitForTimeout(500);
    const chooser=page.waitForEvent('filechooser');
    await click(page,'Chọn PDF / ảnh');
    await (await chooser).setFiles(source);
    await click(page,'Đọc đề bằng Datalab');
    await page.getByText('Bắt đầu làm 1 câu',{exact:true}).waitFor();
    if(rebuildCalls!==0) throw new Error('SVG reconstruction must wait for the user');
    await click(page,'Dựng SVG cho hình');
    await page.screenshot({path:path.join(output,`geometry-${name}-progress.png`)});
    await page.getByText('Nhận diện lại hình',{exact:true}).waitFor();
    if(rebuildCalls!==1) throw new Error(`Expected one reconstruction, got ${rebuildCalls}`);
    if(name==='desktop') await click(page,'Nhận diện lại hình',false);
    await page.screenshot({path:path.join(output,`geometry-${name}-compare.png`)});
    if(name==='mobile') {
      await click(page,'Nhận diện lại hình',false);
      await page.mouse.move(width*.75,height*.6);
      await page.mouse.wheel(0,200);
      await page.waitForTimeout(400);
      await page.screenshot({path:path.join(output,'geometry-mobile-controls.png')});
    }
    await click(page,'Đã đối chiếu · Dùng SVG trong bài làm');
    await click(page,'Bắt đầu làm 1 câu');
    await page.mouse.move(width*.75,300);
    await page.mouse.wheel(0,-20000);
    await page.waitForTimeout(500);
    await page.screenshot({path:path.join(output,`geometry-${name}-attempt.png`)});
    await page.close();
  }
  fs.writeFileSync(path.join(output,'geometry-browser-results.json'),JSON.stringify({errors,viewports:[1440,390],recordedVision:true,automaticReconstruction:true},null,2));
  console.log(JSON.stringify({errors,output}));
  if(errors.length) process.exitCode=1;
} finally {await browser.close();}
