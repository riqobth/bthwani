import {useState} from 'react';
import {Card,Layout,Menu,Space,Typography,theme} from 'antd';
import {navigationGroups} from '../../ui/navigation-groups';
import {OperatorIcon} from '../../ui/OperatorIcon';
export function OperatorExperience(){
 const {token}=theme.useToken();
 const sections=navigationGroups.flatMap(g=>g.items);
 const [section,setSection]=useState(()=>sections.find(([id])=>location.hash.slice(2).split('/')[0]===id)?.[0]??'overview');
 const label=sections.find(([id])=>id===section)?.[1];
 return <Layout style={{minHeight:'100vh'}}>
  <Layout.Sider width={230} theme="dark">
   <Typography.Title level={4} style={{color:token.colorTextLightSolid,padding:16}}>بثواني للمشغل</Typography.Title>
   <Menu theme="dark" mode="inline" selectedKeys={[section]} onClick={({key})=>setSection(key)}
    items={navigationGroups.map(g=>({key:g.key,label:g.label,children:g.items.map(([key,label,icon])=>({key,label,icon:<OperatorIcon name={icon}/>}))}))}/>
  </Layout.Sider>
  <Layout.Content style={{padding:24}}>
   <Space orientation="vertical" size="large">
    <Typography.Title level={2}>{label}</Typography.Title>
    <Card>تجربة ببيانات اصطناعية · لا توجد بيانات تشغيلية أو صلاحيات تنفيذ في المعاينة.</Card>
   </Space>
  </Layout.Content>
 </Layout>;
}
