const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {imports,importViolation,cycles,rawColors,dependencyPath}=require('./check-workspace.cjs');
const app={name:'@bthwani/customer',kind:'apps',dir:'/repo/apps/customer',manifest:{dependencies:{'@bthwani/api-client':'workspace:*'}}};
const api={name:'@bthwani/api-client',kind:'packages',dir:'/repo/packages/api-client',manifest:{exports:{'.':'./src/index.ts'}}};
const merchant={name:'@bthwani/merchant',kind:'apps',dir:'/repo/apps/merchant',manifest:{}};
const units=new Map([app,api,merchant].map(u=>[u.name,u]));
const file=path.join(app.dir,'src/a.ts');
test('native parser covers static, re-export, literal dynamic and type imports',()=>{
 assert.deepEqual(imports(file,"import type {A} from 'a'; export {B} from 'b'; import('c'); type T=import('d').T; const x=require('e');"),['a','b','c','d','e']);
});
test('owner-local and declared public imports remain allowed',()=>{
 assert.equal(importViolation(app,file,'./local',units),undefined);
 assert.equal(importViolation(app,file,'@bthwani/api-client',units),undefined);
});
test('reject relative cross-owner, private, app, missing and undeclared imports',()=>{
 for(const spec of ['../../../packages/api-client/src','@bthwani/api-client/src/index','@bthwani/merchant','@bthwani/missing','openapi-fetch'])assert.ok(importViolation(app,file,spec,units),spec);
});

test('resolve relative source, platform, index and asset imports and reject missing paths',t=>{
 const fs=require('node:fs'),os=require('node:os');
 const {relativeImportExists}=require('./check-workspace.cjs');
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'bthwani-import-test-'));
 t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
 fs.mkdirSync(path.join(dir,'screen'));
 for(const name of ['source.ts','button.native.tsx','screen/index.ts','icon.png'])
  fs.writeFileSync(path.join(dir,name),'');
 const importer=path.join(dir,'entry.ts');
 for(const spec of ['./source','./source.js','./button','./screen','./icon.png'])
  assert.equal(relativeImportExists(importer,spec),true,spec);
 for(const spec of ['./missing','./missing.js','./missing.png','./empty'])
  assert.equal(relativeImportExists(importer,spec),false,spec);
 fs.mkdirSync(path.join(dir,'empty'));
 assert.equal(relativeImportExists(importer,'./empty'),false,'a directory without an entry is not a module');
});
test('reject cycles across workspace packages',()=>{
 const a={...api,manifest:{dependencies:{'@bthwani/ui':'workspace:*'}}};
 const b={name:'@bthwani/ui',manifest:{dependencies:{[a.name]:'workspace:*'}}};
 assert.equal(cycles(new Map([[a.name,a],[b.name,b]])).length,1);
});

test('detect literal UI colors without treating IDs, anchors or semantic tokens as colors',()=>{
 assert.deepEqual(rawColors('a.tsx', '<Box bg="#12634F" color={colors.actionPrimary} style={{borderBottom:"1px solid #e5ece8",backgroundColor:"white"}} id="#123456" />'),['bg=#12634F','borderBottom=1px solid #e5ece8','backgroundColor=white']);
});

test('detect transitive platform coupling and terminate on cycles',()=>{
 const make=(name,dependencies)=>({name,manifest:{dependencies}});
 const operator=make('@bthwani/operator',{'@bthwani/bridge':'workspace:*'});
 const bridge=make('@bthwani/bridge',{'@bthwani/ui-expo':'workspace:*'});
 const ui=make('@bthwani/ui-expo',{'@bthwani/bridge':'workspace:*'});
 const graph=new Map([operator,bridge,ui].map(u=>[u.name,u]));
 assert.deepEqual(dependencyPath(graph,operator.name,ui.name),[operator.name,bridge.name,ui.name]);
 assert.equal(dependencyPath(graph,operator.name,'@bthwani/api-client'),undefined);
});

test('detect named, conditional, functional and local-palette color decisions while allowing semantic roles',()=>{
 const source='<Tag color={active ? "green" : "red"}/><Box style={{backgroundColor:"rgba(0,0,0,.4)"}}/><Box color="onBrand"/><Tag color="success"/>';
 assert.deepEqual(rawColors('a.tsx',source),['color=green','color=red','backgroundColor=rgba(0,0,0,.4)']);
 assert.deepEqual(rawColors('a.tsx','const palette={success:"#00ff00"};'),['palette.success=#00ff00']);
 assert.deepEqual(rawColors('a.tsx','<Box style={{padding:27}} id="#123456"/>'),[]);
});

test('features cannot import route composition',()=>{
 const {featureBoundaryViolation}=require('./check-workspace.cjs');
 assert.ok(featureBoundaryViolation(app,'/repo/apps/customer/src/features/cart/a.ts','../../app/index'));
 assert.equal(featureBoundaryViolation(app,'/repo/apps/customer/src/app/index.ts','../features/cart/a'),undefined);
});
test('detect source cycles including re-exports',()=>{
 const {sourceCycles}=require('./check-workspace.cjs');
 const files=['/repo/a.ts','/repo/b.ts'];
 const sources={'/repo/a.ts':"export * from './b';",'/repo/b.ts':"import './a';"};
 assert.deepEqual(sourceCycles(files,f=>sources[f]),[['/repo/a.ts','/repo/b.ts','/repo/a.ts']]);
});

test('layout direction cannot be overridden by Expo features or shared components',()=>{
 const {directionOverrides}=require('./check-workspace.cjs');
 assert.deepEqual(directionOverrides('sample.tsx','<Stack direction="rtl" dir="ltr" />'),['direction','dir']);
 assert.deepEqual(directionOverrides('sample.tsx',"const s={direction:'ltr',writingDirection:'rtl'}; I18nManager.forceRTL(true)"),['direction','writingDirection','I18nManager']);
 assert.deepEqual(directionOverrides('sample.tsx',"<Body align='right' />; const s={textAlign:'left'}"),['align','textAlign']);
 assert.deepEqual(directionOverrides('sample.tsx',"const transfer={direction:'to_branch'}; <Space />"),[]);
});
