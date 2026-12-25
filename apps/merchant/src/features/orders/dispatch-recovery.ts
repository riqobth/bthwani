import type {Order} from '@bthwani/api-client';

export type CaptainDispatchIntent =
 | {kind:'target';revision:number;captainId:number}
 | {kind:'automatic';revision:number};

// The server replays the exact actor, revision and command. A changed
// revision can only be attributed to this command after that replay succeeds.
export function dispatchRecoveryStep(order:Order|null|undefined,intent:CaptainDispatchIntent):
 'replay'|'review'|'unavailable' {
 if(!order)return 'unavailable';
 const revision=Number(order.revision);
 if(!Number.isSafeInteger(revision)||revision<1)return 'unavailable';
 if(revision===intent.revision+1 && order.deliveryStatus==='offered')return 'replay';
 return 'review';
}
