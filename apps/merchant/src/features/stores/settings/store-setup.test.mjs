import test from 'node:test';
import assert from 'node:assert/strict';
import { canContinueSetup, firstSetupStep } from './store-setup.ts';

const profile = {name:'متجر', city:'', address:'', categoryId:null, activity:'', stage:'draft', revision:'1'};

test('setup resumes at the first missing required field', () => {
 assert.equal(firstSetupStep({...profile,name:' '}),'identity');
 assert.equal(firstSetupStep(profile),'category');
 assert.equal(firstSetupStep({...profile,categoryId:2}),'location');
 assert.equal(firstSetupStep({...profile,categoryId:2,city:'الرياض',address:'شارع'}),'review');
});

test('review requires an active category and complete location', () => {
 const complete = {...profile,categoryId:2,city:'الرياض',address:'شارع'};
 assert.equal(canContinueSetup('review',complete,[2]),true);
 assert.equal(canContinueSetup('review',complete,[3]),false);
 assert.equal(canContinueSetup('review',{...complete,address:' '},[2]),false);
 assert.equal(canContinueSetup('category',complete,[]),false);
 assert.equal(canContinueSetup('identity',{...profile,name:' '},[]),false);
});
