import type {productClient,Session} from '@bthwani/api-client';
import {PayoutPanel,merchantPayoutWorkflow} from '@bthwani/ui/payout';

export function MerchantPayoutPanel(props:{client:ReturnType<typeof productClient>;session:Session;scope:string}){
 return <PayoutPanel {...props} workflow={merchantPayoutWorkflow}/>;
}
