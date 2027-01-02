import assert from 'node:assert/strict';
import test from 'node:test';
import {registerHooks} from 'node:module';

registerHooks({
 resolve(specifier,context,nextResolve){
  if((specifier.startsWith('./')||specifier.startsWith('../'))&&!specifier.endsWith('.ts')&&!specifier.endsWith('.mjs')&&!specifier.endsWith('.js'))
   return nextResolve(`${specifier}.ts`,context);
  return nextResolve(specifier,context);
 },
});

const {parsePublicCities,parsePublicCity}=await import('./geography-validation.ts');

test('public cities accept only active city projection fields',()=>{
 const rows=[{id:3,countryCode:'YE',name:'صنعاء'},{id:4,countryCode:'YE',name:'عدن'}];
 assert.deepEqual(parsePublicCities(rows),rows);
 assert.equal(parsePublicCity(rows[0]).id,3);
});

test('public city parsing rejects private, duplicate, and invalid city projections',()=>{
 for(const value of [
  {id:3,countryCode:'YE',name:'صنعاء',active:true},
  {id:0,countryCode:'YE',name:'صنعاء'},
  {id:3,countryCode:'ye',name:'صنعاء'},
  {id:3,countryCode:'YE',name:' '},
 ])assert.throws(()=>parsePublicCity(value),{status:503});
 assert.throws(()=>parsePublicCities([{id:3,countryCode:'YE',name:'صنعاء'},{id:3,countryCode:'YE',name:'عدن'}]),{status:503});
});
