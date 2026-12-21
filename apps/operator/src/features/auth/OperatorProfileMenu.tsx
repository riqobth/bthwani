import {useEffect,useState} from 'react';
import {Alert,Avatar,Button,Divider,Popover,Radio,Space,Typography} from 'antd';
import {ServiceError,type AccountProfile,type productClient,type Session} from '@bthwani/api-client';
import {setColorPreference,useColorPreference,type ColorPreference} from '../../ui/color-preference';

type Props={client:ReturnType<typeof productClient>;session:Session;loggingOut:boolean;
 onSecurity:()=>void;onLogout:()=>void;onUnauthorized:()=>void};
export function OperatorProfileMenu({client,session,loggingOut,onSecurity,onLogout,onUnauthorized}:Props){
 const [open,setOpen]=useState(false);
 const [profile,setProfile]=useState<AccountProfile|null>(null);
 const [failed,setFailed]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const preference=useColorPreference();
 useEffect(()=>{
  void attempt;
  if(!open){setProfile(null);setFailed(false);return}
  let active=true;setFailed(false);
  void client.me(session).then(p=>{if(active)setProfile(p)},e=>{
   if(!active)return;
   if(e instanceof ServiceError&&e.status===401){onUnauthorized();return}
   setFailed(true);
  });
  return ()=>{active=false};
 },[client,session,open,attempt,onUnauthorized]);
 return <Popover trigger="click" placement="bottomLeft" open={open} onOpenChange={setOpen}
  content={<Space orientation="vertical" style={{minWidth:210,maxWidth:300}}>
   {profile?<><Typography.Text strong>حساب المشغل #{profile.personId}</Typography.Text>
    <Typography.Text type="secondary">{profile.isOperator?'مشغل':'الدور غير متاح'}</Typography.Text></>:
    failed?<Alert type="warning" title="تعذر تحميل بيانات الحساب" action={<Button size="small" onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:<Typography.Text>جارٍ تحميل الحساب…</Typography.Text>}
   <Divider style={{margin:0}}/>
   <Typography.Text>مظهر اللوحة على هذا الجهاز</Typography.Text>
   <Radio.Group aria-label="مظهر اللوحة" value={preference} onChange={e=>setColorPreference(e.target.value as ColorPreference)}>
    <Space orientation="vertical">
     <Radio value="system">حسب النظام</Radio><Radio value="light">فاتح</Radio><Radio value="dark">داكن</Radio>
    </Space>
   </Radio.Group>
   <Divider style={{margin:0}}/>
   <Button onClick={()=>{setOpen(false);onSecurity()}}>أمان الحساب والجلسات</Button>
   <Button danger loading={loggingOut} onClick={()=>{setOpen(false);onLogout()}}>تسجيل الخروج</Button>
  </Space>}>
  <Button aria-label="ملف المشغل" aria-expanded={open} icon={<Avatar size="small">م</Avatar>}>حسابي</Button>
 </Popover>;
}
