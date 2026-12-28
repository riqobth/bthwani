import test from 'node:test';
import assert from 'node:assert/strict';
import {initialLockState,reduceLockState,isPrivacyBlocked} from './lock-state.ts';

const step=(state,type,extra={})=>reduceLockState(state,{type,...extra});
const enabled=()=>step(initialLockState('active'),'loaded',{enabled:true});

test('private screens stay blocked until the preference is read and OS authentication succeeds',()=>{
 let state=initialLockState('active');
 assert.equal(isPrivacyBlocked(state,true),true);
 state=step(state,'loaded',{enabled:true});
 state=step(state,'begin');
 state=step(state,'result',{generation:state.generation,success:false});
 assert.equal(isPrivacyBlocked(state,true),true);
 state=step(state,'begin');
 state=step(state,'result',{generation:state.generation,success:true});
 assert.equal(isPrivacyBlocked(state,true),false);
});

test('background invalidates in-flight authentication and relocks an open session',()=>{
 let state=step(enabled(),'begin');
 const generation=state.generation;
 state=step(state,'lifecycle',{value:'background'});
 state=step(state,'lifecycle',{value:'active'});
 state=step(state,'result',{generation,success:true});
 assert.equal(isPrivacyBlocked(state,true),true);
 state=step(state,'begin');
 state=step(state,'result',{generation:state.generation,success:true});
 assert.equal(isPrivacyBlocked(state,true),false);
 state=step(state,'lifecycle',{value:'background'});
 assert.equal(isPrivacyBlocked(state,true),true);
});

test('inactive OS prompts can finish, but content stays hidden until active',()=>{
 let state=step(enabled(),'begin');
 const generation=state.generation;
 state=step(state,'lifecycle',{value:'inactive'});
 state=step(state,'result',{generation,success:true});
 assert.equal(isPrivacyBlocked(state,true),true);
 state=step(state,'lifecycle',{value:'active'});
 assert.equal(isPrivacyBlocked(state,true),false);
});

test('no session and disabled preferences do not block normal sign-in',()=>{
 let state=step(initialLockState('active'),'loaded',{enabled:false});
 assert.equal(isPrivacyBlocked(state,true),false);
 state=step(state,'load-error');
 assert.equal(isPrivacyBlocked(state,true),true);
 assert.equal(isPrivacyBlocked(state,false),false);
});

test('preference changes require a verified generation and background remains locked',()=>{
 let state=enabled();
 const generation=state.generation;
 state=step(state,'lifecycle',{value:'background'});
 state=step(state,'saved',{enabled:true,generation});
 state=step(state,'lifecycle',{value:'active'});
 assert.equal(isPrivacyBlocked(state,true),true);
 state=step(state,'saved',{enabled:false,generation:state.generation});
 assert.equal(isPrivacyBlocked(state,true),false);
});
