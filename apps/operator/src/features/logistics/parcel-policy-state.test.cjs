const {test}=require('node:test');
const assert=require('node:assert/strict');
const {
  matchesPublishedPolicy, parcelItems, parcelSizes, parcelReturnReasons,
  parcelWeightGrams, policyDraft, policyInput, validPolicyCheckpoint,
}=require('./parcel-policy-state.ts');

const requestId='99513000-0000-4000-8000-000000000002';
test('the policy editor exposes the complete distinct domain vocabulary',()=>{
  assert.deepEqual(parcelItems,['documents','food','electronics','clothing','other']);
  assert.deepEqual(parcelSizes,['small','medium','large','oversized']);
  assert.deepEqual(parcelReturnReasons,['recipient_unavailable','invalid_address','recipient_refused','damaged','other']);
});
test('weight is parsed exactly in grams with Arabic and Persian digits',()=>{
  for(const [text,grams] of [['١٥٫٣٥',15350],['۰٫۰۰۱',1],['500',500000],['2.005',2005],[' 3,1 ',3100]])
    assert.equal(parcelWeightGrams(text),grams);
  for(const text of ['', '0','500.001','1.0001','-1','1.','1e2','Infinity'])
    assert.equal(parcelWeightGrams(text),null,text);
});

test('no policy values are preselected and publication requires explicit limits',()=>{
  const empty=policyDraft(null);
  assert.deepEqual(empty,{version:0,items:[],sizes:[],weight:'',reasons:[]});
  assert.equal(policyInput(empty,requestId),null);
  const draft={...empty,items:['food','documents'],sizes:['medium','small'],weight:'1.250',reasons:[]};
  const input=policyInput(draft,requestId);
  assert.deepEqual(input,{
    requestId,expectedVersion:0,allowedItemTypes:['documents','food'],
    allowedSizeClasses:['medium','small'],maxWeightGrams:1250,returnReasons:[],
  });
  assert.equal(validPolicyCheckpoint(input),true);
  assert.equal(validPolicyCheckpoint({...input,requestId:'00000000-0000-0000-0000-000000000000'}),false);
  assert.equal(validPolicyCheckpoint({...input,allowedItemTypes:['food','food']}),false);
  assert.equal(validPolicyCheckpoint({...input,returnReasons:['unknown']}),false);
  assert.equal(validPolicyCheckpoint({...input,unexpected:true}),false);
  assert.equal(policyInput({...draft,items:['unknown']},requestId),null);
  for(const version of [-1,0.5,NaN,Number.MAX_SAFE_INTEGER])
    assert.equal(policyInput({...draft,version},requestId),null,String(version));
  assert.equal(policyInput({...draft,version:Number.MAX_SAFE_INTEGER-1},requestId).expectedVersion,Number.MAX_SAFE_INTEGER-1);
});

test('a recovered receipt matches the complete policy regardless of set ordering',()=>{
  const policy={version:4,allowedItemTypes:['food','documents'],allowedSizeClasses:['small'],
    maxWeightGrams:1000,returnReasons:['damaged','other'],publishedAt:'2026-12-24T00:00:00Z'};
  const input={requestId,expectedVersion:3,allowedItemTypes:['documents','food'],allowedSizeClasses:['small'],
    maxWeightGrams:1000,returnReasons:['other','damaged']};
  assert.equal(matchesPublishedPolicy(policy,input),true);
  assert.equal(matchesPublishedPolicy(policy,{...input,maxWeightGrams:999}),false);
  assert.equal(matchesPublishedPolicy(policy,{...input,returnReasons:[]}),false);
  assert.equal(matchesPublishedPolicy(policy,{...input,expectedVersion:4}),false);
  assert.deepEqual(policyDraft(policy),{version:4,items:['food','documents'],sizes:['small'],weight:'1',reasons:['damaged','other']});
});
