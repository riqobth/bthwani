export function parcelQuoteExpired(expiresAt?:string|null,now=Date.now()){
  return !!expiresAt&&Date.parse(expiresAt)<=now;
}

export function parcelQuoteTimeLabel(expiresAt:string){
  return new Intl.DateTimeFormat('ar',{timeZone:'Asia/Aden',dateStyle:'medium',timeStyle:'short'}).format(new Date(expiresAt));
}

// Operator input is a local Yemen date and time, down to the minute.
export function parcelQuoteTimeInput(expiresAt?:string|null){
  if(!expiresAt)return '';
  const date=new Date(expiresAt);
  if(!Number.isFinite(date.getTime()))return '';
  const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Aden',year:'numeric',month:'2-digit',day:'2-digit',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(date);
  const part=(type:string)=>parts.find(p=>p.type===type)?.value??'';
  return `${part('year')}-${part('month')}-${part('day')}T${part('hour')}:${part('minute')}`;
}

export function parcelQuoteTimeInstant(input:string):string|null{
  if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(input))return null;
  const date=new Date(`${input}+03:00`);
  if(!Number.isFinite(date.getTime())||parcelQuoteTimeInput(date.toISOString())!==input)return null;
  return date.toISOString();
}
