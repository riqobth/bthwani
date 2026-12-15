// Preserve raw integer input: empty is not zero and wire integers must never round.
export function parseIntegerInput(value:string,min:number,max:number):number|null {
 const text=value.trim().replace(/[٠-٩۰-۹]/g,digit=>String(digit.charCodeAt(0)-(digit.charCodeAt(0)>=0x6f0?0x6f0:0x660)));
 if(!/^[0-9]+$/.test(text))return null;
 const parsed=Number(text);
 return Number.isSafeInteger(parsed)&&parsed>=min&&parsed<=max?parsed:null;
}
