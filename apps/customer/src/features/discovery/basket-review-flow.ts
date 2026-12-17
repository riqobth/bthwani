export type ReviewOutcome={storeId:number;orderId:number};
export type BasketReviewFlow={owner:string; journeyId?:string; selectedStore?:number; outcomes:ReviewOutcome[]};

export function recordReviewOutcome(flow:BasketReviewFlow|undefined,owner:string,storeId:number,orderId:number){
 if(!flow||flow.owner!==owner||flow.selectedStore!==storeId||!Number.isSafeInteger(orderId)||orderId<1)return flow;
 if(flow.outcomes.some(outcome=>outcome.orderId===orderId))return flow;
 return {owner:flow.owner,...(flow.journeyId?{journeyId:flow.journeyId}:{}),outcomes:[...flow.outcomes,{storeId,orderId}]};
}
