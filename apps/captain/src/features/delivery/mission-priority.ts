import type {CaptainTask} from '@bthwani/api-client';

export function offerSecondsLeft(task:CaptainTask,start:number,expires:number,now:number){
 return Math.max(0,Math.ceil((Math.min(expires,start+(task.offerSeconds??0)*1000)-now)/1000));
}
export function prioritizeMissions(tasks:CaptainTask[],start:number,expires:number,now:number){
 const rank={picked_up:0,authorized:1,assigned:2,delivered:3,expired:4,offered:5};
 return tasks.filter(task=>task.stage!=='offered'||offerSecondsLeft(task,start,expires,now)>0)
  .sort((a,b)=>rank[a.stage]-rank[b.stage]||
   (a.stage==='offered'&&b.stage==='offered'?(a.offerSeconds??0)-(b.offerSeconds??0):0)||a.orderId-b.orderId);
}
