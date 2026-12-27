// Prices are expressed in minor currency units per 1,000 base units.
// Return null for a fractional minor unit or an unsafe result.
export function measuredPriceMinor(rateMinor:number,baseAmount:number):number|null{
 if(!Number.isSafeInteger(rateMinor)||rateMinor<0||!Number.isSafeInteger(baseAmount)||baseAmount<0)return null;
 const numerator=BigInt(rateMinor)*BigInt(baseAmount);
 if(numerator%1000n!==0n)return null;
 const price=numerator/1000n;
 return price<=BigInt(Number.MAX_SAFE_INTEGER)?Number(price):null;
}
