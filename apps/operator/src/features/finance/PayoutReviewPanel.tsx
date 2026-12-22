import type {productClient,Session} from '@bthwani/api-client';
import {PayoutReviewWorkspace} from './PayoutReviewWorkspace';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function PayoutReviewPanel(props:Props){
 return <PayoutReviewWorkspace {...props} payoutRole="merchant"/>;
}
export function CaptainPayoutReviewPanel(props:Props){
 return <PayoutReviewWorkspace {...props} payoutRole="captain"/>;
}
