// The public response must describe the same population in all three values.
export function validStoreRatingBreakdown(value:unknown,id:number):value is {
 storeId:number;count:number;total:number;counts:number[];
}{
 if(!value||typeof value!=='object')return false;
 const v=value as Record<string,unknown>;
 if(Object.keys(v).length!==4||v.storeId!==id||!Number.isSafeInteger(v.count)||!Number.isSafeInteger(v.total)||
  typeof v.count!=='number'||typeof v.total!=='number'||v.count<0||v.total<0||
  !Array.isArray(v.counts)||v.counts.length!==5)return false;
 let count=0,total=0;
 for(let i=0;i<5;i++){
  const n:unknown=v.counts[i];
  if(typeof n!=='number'||!Number.isSafeInteger(n)||n<0)return false;
  count+=n;total+=(i+1)*n;
 }
 return Number.isSafeInteger(count)&&Number.isSafeInteger(total)&&count===v.count&&total===v.total;
}
