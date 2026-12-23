/** Product events use Aden time even when a device is in another time zone. */
export function formatProductDateTime(value:string,uses24HourClock?:boolean):string{
 const date=new Date(value);
 if(!Number.isFinite(date.getTime()))return '—';
 try{
  return new Intl.DateTimeFormat('ar-YE',{
   calendar:'gregory',timeZone:'Asia/Aden',year:'numeric',month:'short',day:'numeric',
   hour:'numeric',minute:'2-digit',...(uses24HourClock===undefined?{}:{hour12:!uses24HourClock})
  }).format(date);
 }catch{return '—'}
}
