import {useEffect,useState} from 'react';
import type {Session,productClient} from '@bthwani/api-client';
import {Banner,Button,Stack} from '@bthwani/ui-expo/components';
import {maintenanceToday} from './maintenance-date';

export function MaintenanceDueNotice({client,session,onOpen}:{
  client:ReturnType<typeof productClient>;session:Session;onOpen:()=>void;
}) {
  const [due,setDue]=useState<string|null>(null);
  const [today,setToday]=useState(maintenanceToday);
  useEffect(()=>{
    let live=true;
    void client.captainMaintenanceReminder(session).then(reminder=>{
      if(live)setDue(reminder.nextDue);
    }).catch(()=>{});
    return ()=>{live=false};
  },[client,session]);
  useEffect(()=>{
    if(!due)return;
    const timer=setInterval(()=>setToday(maintenanceToday()),60_000);
    return ()=>clearInterval(timer);
  },[due]);
  if(!due||due>today)return null;
  return <Stack gap="xs">
    <Banner tone="info" role="status">تذكير الصيانة الشخصي مستحق منذ {due}.</Banner>
    <Button variant="ghost" onPress={onOpen}>عرض التذكير</Button>
  </Stack>;
}
