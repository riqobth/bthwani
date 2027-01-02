import type {WalletBalance} from '@bthwani/api-client';

export function walletFunds(wallets:WalletBalance[],currency:string):number|null {
 const matching=wallets.filter(wallet=>wallet.currency===currency);
 return matching.length===0?0:matching.length===1?matching[0]?.balanceMinor??null:null;
}
