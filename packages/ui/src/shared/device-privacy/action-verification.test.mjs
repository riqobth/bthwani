import test from 'node:test';
import assert from 'node:assert/strict';
import {actionVerificationDecision as decide, isCurrentDevicePrompt} from './action-verification.ts';

test('an opted-out device uses the existing session flow', () => {
 assert.equal(decide('off','unavailable',true,false),'allow');
});
test('opted-in actions require an available authenticator', () => {
 assert.equal(decide('on','available',true,false),'prompt');
 for (const support of ['loading','unavailable']) assert.equal(decide('on',support,true,false),'blocked');
});
test('unreadable preferences, background and duplicate prompts never authorize', () => {
 for (const preference of ['loading','error']) assert.equal(decide(preference,'available',true,false),'blocked');
 for (const preference of ['off','on']) {
  assert.equal(decide(preference,'available',false,false),'blocked');
  assert.equal(decide(preference,'available',true,true),'blocked');
 }
});
test('a prompt cannot survive a background or provider replacement', () => {
 assert.equal(isCurrentDevicePrompt(1,1,false),true);
 assert.equal(isCurrentDevicePrompt(1,2,false),false);
 assert.equal(isCurrentDevicePrompt(1,1,true),false);
});
