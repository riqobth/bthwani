import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {offerAlertOperations}=await import('./offer-alerts.ts');
const alert={itemId:8,storeId:4,title:'Rice',measured:false,withdrawn:false,subscribed:true,notified:false,read:false};
test('scopes alert writes and validates their durable response',async()=>{
 let data=alert,seen;
 const operations=offerAlertOperations({
  api:{PUT:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
   DELETE:async(path,options)=>{seen={path,options};return {response:{ok:true},data}}},
  writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal)
 });
 assert.deepEqual(await operations.setOfferAlert({token:'test'},8,true),alert);
 assert.equal(seen.path,'/me/offer-alerts/{id}');
 assert.equal(seen.options.headers['X-Session-Token'],'test');
 assert.equal(seen.options.params.path.id,8);
 await assert.rejects(()=>operations.setOfferAlert({token:'test'},8,false));
 for(const invalid of [{...alert,itemId:9},{...alert,read:true},{...alert,notified:true,subscribed:false},
  {...alert,stockQty:3},{...alert,measured:undefined},{...alert,title:' Rice'}]){
  data=invalid;await assert.rejects(()=>operations.setOfferAlert({token:'test'},8,true));
 }
 data={...alert,subscribed:false};
 assert.deepEqual(await operations.setOfferAlert({token:'test'},8,false),data);
});
test('rejects duplicate, unordered and private alert list records',async()=>{
 let data=[alert];
 const operations=offerAlertOperations({api:{GET:async()=>({response:{ok:true},data})},
  writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await operations.offerAlerts({}),[alert]);
 for(const invalid of [[alert,alert],[{...alert,subscribed:false}],[{...alert,itemId:1},alert]]){
  data=invalid;await assert.rejects(()=>operations.offerAlerts({}));
 }
});

test('validates price comparisons, notification amounts and private writes',async()=>{
 const price={...alert,referencePriceMinor:100,referenceCurrency:'USD',referenceUnit:'unit',
  notifiedPriceMinor:null,comparisonValid:true};
 let data=price,seen;
 const operations=offerAlertOperations({api:{
  GET:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
  PUT:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
  DELETE:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
 },writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await operations.setOfferPriceAlert({token:'test'},8,true),price);
 assert.equal(seen.path,'/me/offer-price-alerts/{id}');
 assert.equal(seen.options.headers['X-Session-Token'],'test');
 for(const invalid of [{...price,referencePriceMinor:0},{...price,referenceCurrency:'usd'},
  {...price,notified:true},{...price,notifiedPriceMinor:80},
  {...price,notified:true,notifiedPriceMinor:100},{...price,comparisonValid:undefined},
  {...price,referenceUnit:' '},{...price,itemId:9},{...price,extra:true}]){
  data=invalid;await assert.rejects(()=>operations.offerPriceAlert({token:'test'},8));
 }
 data={...price,notified:true,notifiedPriceMinor:0,read:true};
 assert.deepEqual(await operations.readOfferPriceAlert({token:'test'},8),data);
 data={...price,subscribed:false};
 assert.deepEqual(await operations.setOfferPriceAlert({token:'test'},8,false),data);
});

test('validates notification preference revisions and sends the expected version',async()=>{
 let data={offerAlertsEnabled:false,storeMarketingEnabled:true,revision:'1'},seen;
 const operations=offerAlertOperations({api:{
  GET:async()=>({response:{ok:true},data}),
  PUT:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
 },writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await operations.customerNotificationPreferences({token:'test'}),data);
 assert.deepEqual(await operations.setCustomerNotificationPreferences({token:'test'},data),data);
 assert.equal(seen.path,'/me/notification-preferences');
 assert.equal(seen.options.body.revision,'1');
 for(const invalid of [{offerAlertsEnabled:false,storeMarketingEnabled:true,revision:'01'},
  {offerAlertsEnabled:true,storeMarketingEnabled:true,revision:'9223372036854775807'},{offerAlertsEnabled:'false',storeMarketingEnabled:true,revision:'1'}]){
  data=invalid;await assert.rejects(()=>operations.customerNotificationPreferences({token:'test'}));
 }
});
