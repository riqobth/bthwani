import {useMemo,useState} from 'react';
import {Button,Card,Empty,Input,Table,Tag,Typography,theme} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import type {StoreSubmission} from '@bthwani/api-client';
import {spacing} from '@bthwani/design-tokens';
import {OperatorIcon} from '../../ui/OperatorIcon';

export function OperationsOverview({submissions,loading,onNavigate,onReload}:{
 submissions:StoreSubmission[];loading:boolean;onNavigate:(key:string)=>void;onReload:()=>Promise<void>;
}){
 const {token}=theme.useToken();
 const [query,setQuery]=useState('');
 const rows=useMemo(()=>{
  const q=query.trim().toLocaleLowerCase();
  return submissions.filter(s=>!q||[s.id,s.name,s.city,s.activity].some(v=>String(v).toLocaleLowerCase().includes(q)));
 },[submissions,query]);
 const metrics=[
  {label:'متاجر بانتظار المراجعة',value:submissions.length,icon:'stores',target:'stores'},
  {label:'مدن في قائمة المراجعة',value:new Set(submissions.map(s=>s.city).filter(Boolean)).size,icon:'geography',target:'geography'},
  {label:'أنشطة في قائمة المراجعة',value:new Set(submissions.map(s=>s.activity).filter(Boolean)).size,icon:'catalog',target:'stores'},
 ] as const;
 const columns:ColumnsType<StoreSubmission>=[
  {title:'رقم المتجر',dataIndex:'id',width:110,render:id=><Typography.Text code>#{id}</Typography.Text>},
  {title:'المتجر',dataIndex:'name',render:(name,s)=><div><Typography.Text strong>{name}</Typography.Text><div style={{color:token.colorTextSecondary}}>{s.city}</div></div>},
  {title:'النشاط',dataIndex:'activity'},
  {title:'الحالة',key:'state',render:()=> <Tag color="warning">بانتظار المراجعة</Tag>},
  {title:'الإجراء',key:'action',render:()=> <Button size="small" onClick={()=>onNavigate('stores')}>فتح القائمة</Button>},
 ];
 return <div style={{display:'grid',minWidth:0,gridTemplateColumns:'minmax(0,1fr)',gap:spacing.xl}}>
  <div className="operator-metrics" style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(min(210px,100%),1fr))',gap:spacing.md}}>
   {metrics.map(m=><Card className="operator-metric" key={m.label} styles={{body:{padding:spacing.lg}}}>
    <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:spacing.md}}>
     <div><Typography.Text className="operator-metric-label" type="secondary">{m.label}</Typography.Text>
      <div style={{fontSize:30,fontWeight:700,lineHeight:1.5}}>{loading?'…':m.value.toLocaleString('ar')}</div>
     </div>
     <span className="operator-metric-icon" style={{display:'grid',placeItems:'center',width:44,height:44,borderRadius:12,background:token.colorFillSecondary,color:token.colorLink}}><OperatorIcon name={m.icon} size={23}/></span>
    </div>
    <Button className="operator-metric-link" type="link" style={{paddingInline:0}} onClick={()=>onNavigate(m.target)}>فتح القسم <OperatorIcon name="arrow" size={15}/></Button>
   </Card>)}
  </div>
  <Card style={{minWidth:0}} styles={{body:{padding:spacing.lg,minWidth:0}}}>
   <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',gap:spacing.md,flexWrap:'wrap',marginBottom:spacing.lg}}>
    <div><Typography.Title level={4} style={{margin:0}}>قائمة مراجعة المتاجر</Typography.Title>
     <Typography.Text type="secondary">طلبات النشر الواردة التي تحتاج إلى قرار.</Typography.Text></div>
    <div style={{display:'flex',gap:spacing.sm,flexWrap:'wrap'}}>
     <Input style={{width:230,maxWidth:"100%"}} prefix={<OperatorIcon name="search" size={17}/>} placeholder="ابحث بالاسم أو المدينة" aria-label="البحث في قائمة المراجعة" allowClear value={query} onChange={e=>setQuery(e.target.value)}/>
     <Button loading={loading} onClick={()=>void onReload()}>تحديث</Button>
    </div>
   </div>
   <Table rowKey="id" columns={columns} dataSource={rows} loading={loading} scroll={{x:640}}
    pagination={{pageSize:8,hideOnSinglePage:true}} locale={{emptyText:<Empty description={query?'لا توجد نتائج للبحث':'لا توجد طلبات نشر بانتظار المراجعة'}/>}}/>
  </Card>
  <Card title="الوصول السريع">
   <div style={{display:'flex',gap:spacing.sm,flexWrap:'wrap'}}>
    {([['support','دعم الطلبات'],['captains','إدارة الكباتن'],['merchants','إدارة التجار'],['ledger','دفتر الأستاذ']] as const).map(([key,label])=>
     <Button key={key} onClick={()=>onNavigate(key)}><OperatorIcon name={key} size={17}/>{label}</Button>)}
   </div>
  </Card>
 </div>;
}
