import assert from 'node:assert/strict';
import test from 'node:test';
import {isDefiniteWriteRejection,ServiceError} from './service-error.ts';

test('only known rejected writes have a definite outcome',()=>{
 for(const status of [400,401,403,404,409])assert.equal(isDefiniteWriteRejection(new ServiceError(status)),true);
 for(const error of [undefined,new Error('network'),{status:400},...[408,429,500,503].map(s=>new ServiceError(s))]){
  assert.equal(isDefiniteWriteRejection(error),false);
 }
});
