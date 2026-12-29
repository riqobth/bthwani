import type {ParticipantOrderSafety,Session} from '@bthwani/api-client';

export type SafetyReader={
 participantOrderSafety:(session:Session,id:number)=>Promise<ParticipantOrderSafety>;
 participantOrderSafetyBatch:(session:Session,ids:number[])=>Promise<ParticipantOrderSafety[]>;
};
type Pending={resolve:(v:ParticipantOrderSafety)=>void;reject:(e:unknown)=>void};
type Batch={requests:Map<number,Pending[]>;scheduled:boolean};
const batches=new WeakMap<SafetyReader,WeakMap<Session,Batch>>();

// Gather cards from the same verified session into bounded requests. Results are
// never retained after the request, and a denied batch is checked individually.
export function readOrderSafety(client:SafetyReader,session:Session,id:number):Promise<ParticipantOrderSafety>{
 let sessions=batches.get(client);
 if(!sessions){sessions=new WeakMap();batches.set(client,sessions)}
 let batch=sessions.get(session);
 if(!batch){batch={requests:new Map(),scheduled:false};sessions.set(session,batch)}
 const current=batch;
 return new Promise((resolve,reject)=>{
  const waiting=current.requests.get(id)??[];
  waiting.push({resolve,reject});current.requests.set(id,waiting);
  if(current.scheduled)return;
  current.scheduled=true;
  setTimeout(()=>{
   const entries=[...current.requests];current.requests.clear();current.scheduled=false;
   for(let start=0;start<entries.length;start+=50){
    const chunk=entries.slice(start,start+50);
    void client.participantOrderSafetyBatch(session,chunk.map(([key])=>key)).then(values=>{
     if(values.length!==chunk.length||values.some((v,i)=>v.orderId!==chunk[i]?.[0]))throw new Error('Invalid safety batch');
     chunk.forEach(([,listeners],i)=>{listeners.forEach(p=>{p.resolve(values[i]!)})});
    }).catch((error:unknown)=>{
     if(!(error instanceof Error)||!('status' in error)||error.status!==404){
      chunk.forEach(([,listeners])=>{listeners.forEach(p=>{p.reject(error)})});return;
     }
     // A revoked grant for one order must not prevent reading other authorized orders.
     chunk.forEach(([key,listeners])=>{
      void client.participantOrderSafety(session,key).then(v=>{listeners.forEach(p=>{p.resolve(v)})},
       e=>{listeners.forEach(p=>{p.reject(e)})});
     });
    });
   }
  },0);
 });
}
