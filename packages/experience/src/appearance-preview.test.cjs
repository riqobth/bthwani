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
