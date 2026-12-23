export function normalizeDecimalDigits(value:string):string {
 return value.replace(/[٠-٩۰-۹]/g,digit=>String(digit.charCodeAt(0)-(digit.charCodeAt(0)>=0x6f0?0x6f0:0x660)));
}

// Trim a bounded decimal fraction without a backtracking expression.
export function trimTrailingZeros(value:string):string {
 let end=value.length;
 while(end>0&&value[end-1]==='0')end--;
 return value.slice(0,end);
}

// Preserve raw integer input: empty is not zero and wire integers must never round.
export function parseIntegerInput(value:string,min:number,max:number):number|null {
 const text=normalizeDecimalDigits(value.trim());
 if(!/^[0-9]+$/.test(text))return null;
 const parsed=Number(text);
 return Number.isSafeInteger(parsed)&&parsed>=min&&parsed<=max?parsed:null;
}
