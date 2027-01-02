import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks } from 'node:module';
registerHooks({resolve(specifier,context,nextResolve){if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))return nextResolve(specifier+'.ts',context);return nextResolve(specifier,context);}});
const { ServiceError } = await import('../../service-error.ts');
const { parseCustomerReservation, parseCustomerReservationPage, parseMerchantReservationWorkspace, parseReservationAvailability, parseReservationOfferDetail } = await import('./validation.ts');
const { reservationOperations } = await import('./reservations.ts');

const baseOffer={id:1,storeId:2,storeName:'منشأة اختبار',categoryId:3,categoryName:'شاليهات',title:'شاليه',summary:'لليلة',mode:'date_range',appointmentDurationMinutes:null,priceUnit:'day',unitPriceMinor:12000,currency:'YER',revision:'1',city:'صنعاء',description:'وصف',terms:'شروط',capacity:2};
const reservation={id:10,storeId:2,storeName:'منشأة اختبار',offerId:1,offerTitle:'شاليه',offerRevision:'1',categoryId:3,mode:'date_range',startsAtUtc:'2026-12-31T00:00:00Z',endsAtUtc:'2027-01-02T00:00:00Z',storeTimeZone:'Asia/Aden',quantity:1,priceUnit:'day',unitPriceMinor:12000,totalMinor:24000,currency:'YER',acceptedTerms:'شروط',state:'requested',revision:'1',createdAt:'2026-12-30T12:00:00Z',contactName:'عميل تجريبي',contactPhone:'+967711111111'};
const context=(api)=>({api,headers:()=>({}),writeHeaders:()=>({}),bounded:async run=>run(new AbortController().signal)});
const goodInput={requestId:'00000000-0000-4000-8000-000000000001',offerId:1,expectedOfferRevision:'1',mode:'date_range',startDate:'2026-12-31',endDate:'2027-01-02',startLocal:null,quantity:1,contactName:'عميل تجريبي',phone:'+967711111111',contactConsentVersion:'reservation-contact-v1'};

test('reservation offer detail parser checks one shared date-range offer shape',()=>{
 assert.equal(parseReservationOfferDetail(baseOffer).capacity,2);
 assert.throws(()=>parseReservationOfferDetail({...baseOffer,priceUnit:'hour'}),ServiceError);
 assert.throws(()=>parseReservationOfferDetail({...baseOffer,capacity:0}),ServiceError);
});

test('reservation offer query forwards category and direct search before pagination',async()=>{
 let request;
 const operations=reservationOperations(context({GET:async(path,options)=>{
  assert.equal(path,'/reservations/offers');request=options.params.query;
  return {response:{ok:true},data:{items:[{...baseOffer,description:undefined}],nextAfter:0}};
 }}));
 const page=await operations.publicReservationOffers({categoryId:3,query:'شاليه'});
 assert.equal(request.categoryId,3);assert.equal(request.query,'شاليه');
 assert.equal(page.items.length,1);assert.equal(page.nextAfter,0);
 await assert.rejects(()=>operations.publicReservationOffers({query:' '.repeat(101)}),{status:400});
});

test('availability and reservation parsers retain Store time zone and consent-bound contact',()=>{
 const availability={available:true,remaining:2,capacity:2,startsAtUtc:'2026-12-31T00:00:00Z',endsAtUtc:'2027-01-01T00:00:00Z',storeTimeZone:'Asia/Aden',availabilityRevision:'1'};
 assert.equal(parseReservationAvailability(availability).storeTimeZone,'Asia/Aden');
 assert.equal(parseCustomerReservation(reservation).contactPhone,'+967711111111');
 assert.throws(()=>parseCustomerReservation({...reservation,totalMinor:24000.5}),ServiceError);
});

test('Merchant workspace can hide terminal customer contact while retaining reservation history',()=>{
 const terminal={...reservation,state:'declined',contactName:null,contactPhone:null};
 const workspace={storeId:2,eligible:false,shoppingEnabled:true,categoryId:3,storeTimeZone:'Asia/Aden',offers:[{id:1,storeId:2,categoryId:3,title:'شاليه',description:'',terms:'شروط',mode:'date_range',appointmentDurationMinutes:null,priceUnit:'day',unitPriceMinor:12000,currency:'YER',state:'paused',revision:'2',capacity:2,availabilityRevision:'1'}],blocks:[],reservations:[terminal],nextAfter:10};
 assert.equal(parseMerchantReservationWorkspace(workspace,2).reservations[0].contactPhone,null);
 assert.equal(parseMerchantReservationWorkspace(workspace,2).categoryId,3);
 assert.throws(()=>parseMerchantReservationWorkspace(workspace,3),ServiceError);
});

test('create request sends only reservation details and has no payment side effect',async()=>{
 const calls=[];
 const operations=reservationOperations(context({POST:async(path,options)=>{calls.push([path,options]);return {response:{ok:true},data:reservation};}}));
 const result=await operations.createCustomerReservation({mode:'browser'},goodInput);
 assert.equal(result.state,'requested');
 assert.equal(calls[0][0],'/me/reservations');
 assert.deepEqual(calls[0][1].body,goodInput);
 assert.equal('payment' in calls[0][1].body,false);
 assert.equal('deposit' in calls[0][1].body,false);
});

test('appointment requests require local start time and reject date-range fields',async()=>{
 let called=false;
 const operations=reservationOperations(context({POST:async()=>{called=true;throw Error('must not send');}}));
 const invalid={...goodInput,mode:'appointment',startLocal:null};
 await assert.rejects(()=>operations.createCustomerReservation({mode:'browser'},invalid),ServiceError);
 assert.equal(called,false);
});

test('offset pagination accepts active-first pages and rejects duplicate ids or backward cursor',async()=>{
 const olderActive={...reservation,id:5,state:'requested'};
 const newerTerminal={...reservation,id:20,state:'cancelled'};
 let operations=reservationOperations(context({GET:async()=>({response:{ok:true},data:{items:[olderActive,newerTerminal],nextAfter:100}})}));
 const page=await operations.customerReservations({mode:'browser'},100);
 assert.equal(page.items.length,2);
 assert.equal(page.nextAfter,100);
 operations=reservationOperations(context({GET:async()=>({response:{ok:true},data:{items:[olderActive,olderActive],nextAfter:100}})}));
 await assert.rejects(()=>operations.customerReservations({mode:'browser'},0),ServiceError);
 operations=reservationOperations(context({GET:async()=>({response:{ok:true},data:{items:[olderActive],nextAfter:50}})}));
 await assert.rejects(()=>operations.customerReservations({mode:'browser'},100),ServiceError);
});

test('parseCustomerReservationPage accepts active-first descending ids and rejects duplicates',()=>{
 const confirmed={...reservation,id:2,state:'confirmed'};
 const cancelled={...reservation,id:1,state:'cancelled'};
 const parsed=parseCustomerReservationPage({items:[confirmed,cancelled],nextAfter:0});
 assert.deepEqual(parsed.items.map(item=>item.id),[2,1]);
 assert.throws(()=>parseCustomerReservationPage({items:[confirmed,confirmed],nextAfter:0}),ServiceError);
});

test('merchantReservationAttention validates non-negative integer pendingCount',async()=>{
 const operations=reservationOperations(context({GET:async(path)=>{
  assert.equal(path,'/merchant/stores/{storeId}/reservation-attention');
  return {response:{ok:true},data:{pendingCount:3}};
 }}));
 const result=await operations.merchantReservationAttention({mode:'browser'},2);
 assert.equal(result.pendingCount,3);
 const bad=reservationOperations(context({GET:async()=>({response:{ok:true},data:{pendingCount:-1}})}));
 await assert.rejects(()=>bad.merchantReservationAttention({mode:'browser'},2),ServiceError);
});

test('reservation notification history and read operations enforce descending ids and read flag',async()=>{
 const item={id:5,reservationId:10,storeId:2,offerId:1,offerTitle:'شاليه',storeName:'منشأة اختبار',kind:'confirmed',createdAt:'2026-12-30T12:00:00Z',read:false};
 const operations=reservationOperations(context({
  GET:async()=>({response:{ok:true},data:{items:[item,{...item,id:4}],more:false}}),
  POST:async()=>({response:{ok:true},data:{...item,read:true}}),
 }));
 const page=await operations.listCustomerReservationNotifications({mode:'browser'});
 assert.equal(page.items.length,2);
 const read=await operations.readCustomerReservationNotification({mode:'browser'},5);
 assert.equal(read.read,true);
 const badOrder=reservationOperations(context({GET:async()=>({response:{ok:true},data:{items:[item,{...item,id:6}],more:false}})}));
 await assert.rejects(()=>badOrder.listCustomerReservationNotifications({mode:'browser'}),ServiceError);
 const badRead=reservationOperations(context({POST:async()=>({response:{ok:true},data:item})}));
 await assert.rejects(()=>badRead.readCustomerReservationNotification({mode:'browser'},5),ServiceError);
});
