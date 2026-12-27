import {useEffect,useState} from 'react';
import {Avatar,Button,Divider,Popover,Radio,Space,Typography} from 'antd';
import {controlMetrics,spacing,typography} from '@bthwani/design-tokens';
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
 // Account actions must be usable as soon as the disclosure opens. The
 // default zoom transition transforms their hit targets during a gesture.
 return <Popover trigger="click" placement="bottom" arrow={false} open={open} onOpenChange={setOpen} motion={{motionName:''}} destroyOnHidden
  content={<Space orientation="vertical" style={{width:'min(260px, calc(100vw - 48px))'}}>
   {/* Reserve the same space for every account read state. A delayed profile
       response must not move the security and logout controls during a tap. */}
   <div role="status" aria-busy={!profile&&!failed} style={{height:controlMetrics.compactHeight+typography.body.lineHeight+spacing.sm,
    display:'flex',flexDirection:'column',justifyContent:'center',gap:spacing.xs}}>
    {profile?<><Typography.Text strong>حساب المشغل #{profile.personId}</Typography.Text>
     <Typography.Text type="secondary">{profile.isOperator?'مشغل':'الدور غير متاح'}</Typography.Text></>:
     failed?<><Typography.Text type="warning">تعذر تحميل بيانات الحساب</Typography.Text>
      <Button style={{minHeight:controlMetrics.compactHeight}} onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></>:
      <Typography.Text>جارٍ تحميل الحساب…</Typography.Text>}
   </div>
   <Divider style={{margin:0}}/>
   <Typography.Text>مظهر اللوحة على هذا الجهاز</Typography.Text>
   <Radio.Group aria-label="مظهر اللوحة" value={preference} onChange={e=>setColorPreference(e.target.value as ColorPreference)}>
    <Space orientation="vertical">
     <Radio value="system">حسب النظام</Radio><Radio value="light">فاتح</Radio><Radio value="dark">داكن</Radio>
    </Space>
   </Radio.Group>
   <Divider style={{margin:0}}/>
   <Button style={{minHeight:controlMetrics.compactHeight}} onClick={()=>{setOpen(false);onSecurity()}}>أمان الحساب والجلسات</Button>
   <Button danger style={{minHeight:controlMetrics.compactHeight}} loading={loggingOut} disabled={loggingOut} onClick={()=>{setOpen(false);onLogout()}}>تسجيل الخروج</Button>
  </Space>}>
  <Button className="operator-profile-trigger" style={{minHeight:controlMetrics.compactHeight}} aria-label="ملف المشغل" aria-expanded={open} icon={<Avatar size="small">م</Avatar>}><span className="operator-profile-label">حسابي</span></Button>
 </Popover>;
}
