const {test}=require('node:test');
const assert=require('node:assert/strict');
const preview=import('./appearance-preview.ts');

test('preview accepts only supported appearance and banner fields',async()=>{
 const {parseAppearancePreview}=await preview;
 const banner={id:7,title:'عرض',subtitle:'',ctaLabel:'تصفح',tone:'accent',targetRoute:'browse'};
 assert.deepEqual(parseAppearancePreview({accent:'#2455E6',font:'cairo',scheme:'dark',banner}),
  {accent:'#2455E6',font:'cairo',scheme:'dark',banner});
 assert.deepEqual(parseAppearancePreview({accent:'#2455E6',store:{template:'featured',accent:'#176344'},storeName:'متجر'}),
  {accent:'#2455E6',store:{template:'featured',accent:'#176344'},storeName:'متجر'});
 for(const value of [null,{accent:'red'},{accent:'#2455E6',font:'unknown'},
  {accent:'#2455E6',scheme:'auto'},{accent:'#2455E6',banner:{...banner,targetRoute:'javascript:alert(1)'}},
  {accent:'#2455E6',banner:{...banner,title:''}},
  {accent:'#2455E6',store:{template:'featured',accent:'invalid'}},
  {accent:'#2455E6',store:{template:'featured',accent:'#176344'},storeName:''}])assert.equal(parseAppearancePreview(value),null);
});
test('preview host requires an exact secure origin or local development host',async()=>{
 const {previewHostOrigin}=await preview;
 const local=new URL('http://customer.localhost:60279/?appearancePreview=1');
 assert.equal(previewHostOrigin(local),'http://operator.localhost:60279');
 assert.equal(previewHostOrigin(new URL('https://customer.example')),null);
 assert.equal(previewHostOrigin(local,'https://operator.example'),'https://operator.example');
 assert.equal(previewHostOrigin(local,'https://operator.example/path'),null);
 assert.equal(previewHostOrigin(local,'http://untrusted.example'),null);
});

test('preview rejects malformed optional banner, store, scheme and font values',async()=>{
 const {parseAppearancePreview}=await preview;
 const accent='#2455E6', banner={id:7,title:'Banner',subtitle:'',ctaLabel:'Browse',tone:'accent',targetRoute:'browse'};
 assert.deepEqual(parseAppearancePreview({accent}),{accent});
 assert.deepEqual(parseAppearancePreview({accent,font:undefined,scheme:undefined,store:undefined,banner:undefined}),{accent});
 for(const bad of [false,{},[],{accent:null},{accent,scheme:1},{accent,font:1},{accent,store:null},
   {accent,store:{template:'featured',accent:'#176344'},storeName:1},
   {accent,store:{template:'featured',accent:'#176344'},storeName:'x'.repeat(121)},
   ...[null,1,{}, {...banner,id:0},{...banner,id:1.5},{...banner,id:'7'},
     {...banner,title:1},{...banner,title:'x'.repeat(121)},{...banner,subtitle:1},{...banner,subtitle:'x'.repeat(241)},
     {...banner,ctaLabel:1},{...banner,ctaLabel:'x'.repeat(49)},{...banner,tone:1},{...banner,tone:'bad'},
     {...banner,targetRoute:1},{...banner,targetRoute:'store:0'}].map(banner=>({accent,banner}))]){
  assert.equal(parseAppearancePreview(bad),null);
 }
 for(const targetRoute of ['none','browse','parcels','rides','store:123']){
  assert.equal(parseAppearancePreview({accent,banner:{...banner,targetRoute}}).banner.targetRoute,targetRoute);
 }
});
test('preview handshake receives only the exact parent and approved origin and detaches on cleanup',async t=>{
 const {isEmbeddedAppearancePreview,subscribeAppearancePreview,previewHostOrigin,previewReady,previewMessage}=await preview;
 const origin='http://operator.localhost:60279', accepted=[],messages=[], listeners=new Map();
 const previous=Object.getOwnPropertyDescriptor(globalThis,'window');
 t.after(()=>{if(previous)Object.defineProperty(globalThis,'window',previous);else delete globalThis.window;});
 const parent={postMessage(value,target){messages.push([value,target]);}};
 const w={location:{href:'http://customer.localhost:60279/?appearancePreview=1'},parent,
  addEventListener(name,fn){listeners.set(name,fn)},removeEventListener(name,fn){assert.equal(listeners.get(name),fn);listeners.delete(name)}};
 Object.defineProperty(globalThis,'window',{configurable:true,writable:true,value:w});
 assert.equal(isEmbeddedAppearancePreview(),true);
 assert.equal(previewHostOrigin(new URL(w.location.href),origin),origin);
 assert.equal(previewHostOrigin(new URL(w.location.href),'not an origin'),null);
 const unsubscribe=subscribeAppearancePreview(v=>accepted.push(v));
 assert.deepEqual(messages,[[{type:previewReady},origin]]);
 const event={source:parent,origin,data:{type:previewMessage,value:{accent:'#2455E6'}}};
 const handler=listeners.get('message');
 for(const bad of [{...event,source:{}},{...event,origin:'https://untrusted.invalid'},{...event,data:{type:'other'}},{...event,data:{type:previewMessage,value:{accent:'red'}}}])handler(bad);
 assert.deepEqual(accepted,[]);
 handler(event);assert.deepEqual(accepted,[{accent:'#2455E6'}]);
 unsubscribe();assert.equal(listeners.size,0);
 w.parent=w;assert.equal(isEmbeddedAppearancePreview(),false);subscribeAppearancePreview(()=>assert.fail())();
 w.parent=parent;w.location.href='http://customer.localhost:60279/';assert.equal(isEmbeddedAppearancePreview(),false);
 w.location.href='http://127.0.0.1:60279/?appearancePreview=1';subscribeAppearancePreview(()=>assert.fail())();
 assert.equal(listeners.size,0);assert.equal(messages.length,1);
});
