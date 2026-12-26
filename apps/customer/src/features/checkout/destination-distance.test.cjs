const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {destinationDistanceMeters,assessDestinationLocation,destinationReviewBlocks}=require(path.join(
 process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/checkout/destination-distance.js'));

const destination={latitude:15,longitude:44};
const located=(latitude,longitude,accuracy=20)=>({status:'located',point:{latitude,longitude},accuracy});

test('distance handles identical points, longitude wrap and invalid coordinates',()=>{
 assert.equal(destinationDistanceMeters(destination,destination),0);
 const across=destinationDistanceMeters({latitude:0,longitude:179.999},{latitude:0,longitude:-179.999});
 assert.ok(across>220&&across<225);
 for(const point of [{latitude:91,longitude:0},{latitude:0,longitude:181},{latitude:NaN,longitude:0}]){
  assert.equal(destinationDistanceMeters(point,destination),null);
 }
});

test('denied, unavailable and inaccurate location do not require confirmation',()=>{
 assert.deepEqual(assessDestinationLocation({status:'denied'},destination),{kind:'denied'});
 assert.deepEqual(assessDestinationLocation({status:'unavailable'},destination),{kind:'unavailable'});
 for(const accuracy of [null,NaN,-1,501]){
  assert.deepEqual(assessDestinationLocation(located(15,44,accuracy),destination),{kind:'unavailable'});
 }
 assert.deepEqual(assessDestinationLocation(located(100,44),destination),{kind:'unavailable'});
 assert.equal(assessDestinationLocation(located(15,44),destination).kind,'near');
 assert.equal(destinationReviewBlocks(null,'address A'),false);
});

test('a distant recipient may be confirmed and a changed destination needs a new review',()=>{
 const assessment=assessDestinationLocation(located(15.02,44),destination);
 assert.equal(assessment.kind,'far');
 assert.ok(assessment.meters>2000);
 const review={key:'address A',confirmed:false};
 assert.equal(destinationReviewBlocks(review,'address A'),true);
 assert.equal(destinationReviewBlocks({...review,confirmed:true},'address A'),false);
 assert.equal(destinationReviewBlocks(review,'address B'),false);
 assert.equal(destinationReviewBlocks(review,null),false);
});
