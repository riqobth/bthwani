type TimedContent = {endsAt?:string|null};

// Expiry is exclusive. Invalid timestamps must never keep content visible.
export function publicContentWindow<T extends TimedContent>(items:T[],now:number){
 let nextRefresh=now+30000;
 const eligible=items.filter(item=>{
  if(item.endsAt==null)return true;
  const end=Date.parse(item.endsAt);
  if(!Number.isFinite(end)||end<=now)return false;
  nextRefresh=Math.min(nextRefresh,end);
  return true;
 });
 return {items:eligible,refreshAfter:nextRefresh-now};
}
