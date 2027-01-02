import assert from 'node:assert/strict';
import test from 'node:test';
import {registerHooks} from 'node:module';

registerHooks({
 resolve(specifier,context,next) {
  try { return next(specifier,context); }
  catch (error) {
   if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
   throw error;
  }
 },
});

const {createClientContext}=await import('./client-context.ts');

test('browser login reuses an already authenticated same-origin session',async()=>{
 const originalWindow=globalThis.window,originalFetch=globalThis.fetch,calls=[];
 globalThis.window={location:{origin:'http://customer.localhost:60279'}};
 globalThis.fetch=async(url,options)=>{
  calls.push({url,options});
  return new Response(JSON.stringify({active:true}),{status:200,headers:{'Content-Type':'application/json'}});
 };
 try{
  const context=createClientContext('http://customer.localhost:60279','http://customer.localhost:60279','browser');
  assert.deepEqual(await context.login('customer@example.invalid','synthetic-password',new AbortController().signal),{mode:'browser'});
  assert.equal(calls.length,1);
  assert.equal(calls[0].url,'http://customer.localhost:60279/sessions/whoami');
  assert.equal(calls[0].options.credentials,'same-origin');
 }finally{
  globalThis.fetch=originalFetch;
  if(originalWindow===undefined)delete globalThis.window;else globalThis.window=originalWindow;
 }
});

test('browser login starts the synthetic login flow when there is no active session',async()=>{
 const originalWindow=globalThis.window,originalFetch=globalThis.fetch,calls=[];
 globalThis.window={location:{origin:'http://customer.localhost:60279'}};
 globalThis.fetch=async(url,options)=>{
  calls.push({url,options});
  if(String(url).endsWith('/sessions/whoami'))return new Response('',{status:401});
  if(String(url).endsWith('/self-service/login/browser'))return new Response(JSON.stringify({id:'flow-id',ui:{nodes:[{attributes:{name:'csrf_token',value:'csrf'}}]}}),{status:200});
  return new Response('',{status:200});
 };
 try{
  const context=createClientContext('http://customer.localhost:60279','http://customer.localhost:60279','browser');
  assert.deepEqual(await context.login('customer@example.invalid','synthetic-password',new AbortController().signal),{mode:'browser'});
  assert.deepEqual(calls.map(call=>new URL(call.url).pathname),[
   '/sessions/whoami','/self-service/login/browser','/self-service/login',
  ]);
 }finally{
  globalThis.fetch=originalFetch;
  if(originalWindow===undefined)delete globalThis.window;else globalThis.window=originalWindow;
 }
});
