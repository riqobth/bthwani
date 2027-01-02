import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({
 resolve(specifier,context,next){
  try{return next(specifier,context)}
  catch(error){
   if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
   throw error;
  }
 },
});
const {parseAppearancePreview,previewHostOrigin,subscribeAppearancePreview,previewMessage,previewReady}=
 await import('./preview.ts');

test('appearance previews accept only valid colors, store values and routes',()=>{
 const preview={accent:'#176344',store:{template:'classic',accent:'#2455E6'},
  banner:{id:1,title:'عنوان',subtitle:'وصف',ctaLabel:'فتح',tone:'accent',placement:'discovery',destination:{kind:'store',storeId:1}}};
 assert.deepEqual(parseAppearancePreview(preview),preview);
 for(const invalid of [
  {...preview,accent:'red'},
  {...preview,store:{...preview.store,css:'body {}'}},
  {...preview,banner:{...preview.banner,destination:{kind:'store',storeId:1,href:'https://example.com'}}},
  {...preview,banner:{...preview.banner,id:0}},
 ])assert.equal(parseAppearancePreview(invalid),null);
});

test('preview messages require the configured parent and its origin',()=>{
 const parent={postMessage:(message,origin)=>sent.push({message,origin})};
 const sent=[];let listener;
 const fake={parent,location:{href:'http://customer.localhost:60279/?appearancePreview=1'},
  addEventListener:(_,fn)=>{listener=fn},removeEventListener:(_,fn)=>{if(listener===fn)listener=undefined}};
 const previous=globalThis.window;globalThis.window=fake;
 try{
  const received=[];const stop=subscribeAppearancePreview(value=>received.push(value));
  assert.deepEqual(sent,[{message:{type:previewReady},origin:'http://operator.localhost:60279'}]);
  const data={type:previewMessage,value:{accent:'#176344'}};
  listener({source:{},origin:'http://operator.localhost:60279',data});
  listener({source:parent,origin:'https://example.com',data});
  listener({source:parent,origin:'http://operator.localhost:60279',data});
  assert.deepEqual(received,[data.value]);stop();assert.equal(listener,undefined);
  assert.equal(previewHostOrigin(new URL('https://customer.example/'),'https://operator.example/path'),null);
 }finally{if(previous===undefined)delete globalThis.window;else globalThis.window=previous;}
});
