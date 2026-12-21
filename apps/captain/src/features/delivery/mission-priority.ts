import type {CaptainTask} from '@bthwani/api-client';

export function offerSecondsLeft(task:CaptainTask,start:number,expires:number,now:number){
 return Math.max(0,Math.ceil((Math.min(expires,start+(task.offerSeconds??0)*1000)-now)/1000));
}
export function prioritizeMissions(tasks:CaptainTask[],start:number,expires:number,now:number){
 // The server orders tasks by current custody stage and offer expiry.
 // Hide offers that expire while the board remains open.
 return tasks.filter(task=>task.stage!=='offered'||offerSecondsLeft(task,start,expires,now)>0);
}
