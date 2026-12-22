export type ReviewOutcome={storeId:number;orderId:number};
export type BasketReviewFlow={owner:string; journeyId?:string; selectedStore?:number; outcomes:ReviewOutcome[]};

export function recordReviewOutcome(flow:BasketReviewFlow|undefined,owner:string,storeId:number,orderId:number){
 if(!flow||flow.owner!==owner||flow.selectedStore!==storeId||!Number.isSafeInteger(orderId)||orderId<1)return flow;
 if(flow.outcomes.some(outcome=>outcome.orderId===orderId))return flow;
 return {owner:flow.owner,...(flow.journeyId?{journeyId:flow.journeyId}:{}),outcomes:[...flow.outcomes,{storeId,orderId}]};
}

type RecordedJourney={journeyId:string;stores:{requestId:string;storeId:number;state:string;orderId:number|null}[]};

// A recovered attempt belongs to a review only when its exact request is in
// that review. Store identity alone can match an unrelated checkout.
export function recordRecoveredReviewOutcome(
 flow:BasketReviewFlow|undefined,owner:string,requestId:string,storeId:number,orderId:number,
 journeys:RecordedJourney[]
){
 if(!flow||flow.owner!==owner||!flow.journeyId)return flow;
 const journey=journeys.find(item=>item.journeyId===flow.journeyId);
 const attempt=journey?.stores.find(item=>item.requestId===requestId&&item.storeId===storeId);
 if(!attempt||attempt.state==='closed'||(attempt.state==='recorded'&&attempt.orderId!==orderId))return flow;
 if(flow.outcomes.some(outcome=>outcome.orderId===orderId))return flow;
 return recordReviewOutcome({...flow,selectedStore:storeId},owner,storeId,orderId);
}
