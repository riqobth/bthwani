import type {WeeklyHours,WeeklyHoursPeriod} from '@bthwani/api-client';

const weekdayIndex:Record<string,number>={Sun:0,Mon:1,Tue:2,Wed:3,Thu:4,Fri:5,Sat:6};
const weekdayFormatter=new Intl.DateTimeFormat('en-US',{timeZone:'Asia/Aden',weekday:'short'});

/** Return the portions of the weekly schedule falling on the local calendar day. */
export function cityHoursToday(hours:WeeklyHours,instant:Date):WeeklyHoursPeriod[]{
 const day=weekdayIndex[weekdayFormatter.format(instant)];
 if(day===undefined)return [];
 const previous=hours[(day+6)%7]??[];
 const carry=previous.filter(p=>p.opensAt>p.closesAt&&p.closesAt!=='00:00')
  .map(p=>({opensAt:'00:00',closesAt:p.closesAt}));
 const current=(hours[day]??[]).map(p=>({opensAt:p.opensAt,closesAt:p.opensAt>p.closesAt?'24:00':p.closesAt}));
 return [...carry,...current];
}
