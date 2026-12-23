import type {Session} from '@bthwani/api-client';
import type {PayoutWorkflow} from './PayoutPanel';

export const merchantPayoutWorkflow:PayoutWorkflow={
 role:'merchant',
 balances:(c,s)=>c.merchantWallets(s),
 destinations:(c,s)=>c.merchantPayoutDestinations(s),
 list:(c,s)=>c.merchantPayouts(s),
 get:(c,s,id)=>c.merchantPayout(s,id),
 request:(c,s,input)=>c.requestMerchantPayout(s,input),
 cancel:(c,s,id)=>c.cancelMerchantPayout(s,id),
};
export const captainPayoutWorkflow:PayoutWorkflow={
 role:'captain',
 balances:async(c,s)=> (await c.captainEarnings(s)).balances.map(b=>({currency:b.currency,balanceMinor:b.availableMinor,confirmedMinor:b.confirmedMinor,codReservedMinor:b.codReservedMinor})),
 destinations:(c,s)=>c.captainPayoutDestinations(s),
 list:(c,s)=>c.captainPayouts(s),
 get:(c,s,id)=>c.captainPayout(s,id),
 request:(c,s,input)=>c.requestCaptainPayout(s,input),
 cancel:(c,s,id)=>c.cancelCaptainPayout(s,id),
};
