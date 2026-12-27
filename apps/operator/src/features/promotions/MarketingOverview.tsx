import {useEffect,useState} from 'react';
import {useNavigate} from 'react-router';
import {Alert,Button,Card,Empty,Space,Spin,Table,Typography} from 'antd';
import {ServiceError,formatMoney,type MarketingResults,type OperatorMarketingCampaign,type Session,type productClient} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;onNavigate:(key:string,id?:number)=>void;onUnauthorized:()=>void};

export function MarketingOverview({client,session,onNavigate,onUnauthorized}:Props){
 const navigate=useNavigate();
 const [campaigns,setCampaigns]=useState<OperatorMarketingCampaign[]|null>(null);
 const [results,setResults]=useState<MarketingResults|null>(null);
 const [errors,setErrors]=useState<string[]>([]);
 const [loading,setLoading]=useState(true);
 const [revision,setRevision]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: revision requests a fresh snapshot.
 useEffect(()=>{
  let current=true;
  setLoading(true);setErrors([]);setCampaigns(null);setResults(null);
  void Promise.allSettled([client.operatorCampaigns(session),client.operatorMarketingResults(session,7)]).then(([c,r])=>{
   if(!current)return;
   if([c,r].some(x=>x.status==='rejected'&&x.reason instanceof ServiceError&&x.reason.status===401)){
    onUnauthorized();return;
   }
   if(c.status==='fulfilled')setCampaigns(c.value);
   if(r.status==='fulfilled')setResults(r.value);
   const failures=[c,r].filter(x=>x.status==='rejected');
   setErrors(failures.map(x=>x.reason instanceof ServiceError&&(x.reason.status===401||x.reason.status===403)?'الوصول إلى بيانات التسويق غير متاح.':'تعذر تحميل بعض بيانات التسويق.'));
   setLoading(false);
  });
  return ()=>{current=false};
 },[client,session,revision,onUnauthorized]);
 const now=Date.now();
 const active=campaigns?.filter(c=>c.enabled&&Date.parse(c.startsAt)<=now&&now<Date.parse(c.endsAt));
 const refunds=new Set(results?.rows.filter(r=>r.refundedOrders>0).map(r=>r.campaignId));
 const ready=campaigns?.filter(c=>c.eligibleNow&&!c.featured);
 const scheduled=campaigns?.filter(c=>c.enabled&&Date.parse(c.startsAt)>now);
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="اشتراك التوصيل">
   <Space orientation="vertical">
    <Typography.Text type="secondary">دراسة محلية لشروط التغطية والتكلفة والتجديد. لا توجد خطة منشورة أو رسوم مفعّلة.</Typography.Text>
    <Button onClick={()=>onNavigate('delivery-subscriptions')}>فتح اشتراكات التوصيل</Button>
   </Space>
  </Card>
  {errors.length?<Alert type="warning" showIcon title={[...new Set(errors)].join(' ')} action={<Button onClick={()=>setRevision(n=>n+1)}>إعادة المحاولة</Button>}/>:null}
  {loading?<Spin/>:<>
   <Space wrap size="middle">
    {([
     ['حملات جارية',active?.length,'active'],
     ['حملات مجدولة',scheduled?.length,'scheduled'],
     ['حملات مميزة',campaigns?.filter(c=>c.featured).length,'featured'],
    ] as const).map(([label,count,filter])=><Card key={filter} title={label}>
     <Typography.Title level={3} style={{margin:0}}>{count??'—'}</Typography.Title>
     <Button type="link" onClick={()=>navigate('/marketing-campaigns?state='+filter)}>عرض الحملات</Button>
    </Card>)}
   </Space>
   {ready?.length?<Alert showIcon type="info" title={`فرص النمو · ${ready.length} من الحملات مؤهلة الآن بإذن المتجر. راجع التغطية قبل الإبراز.`}
    action={<Button onClick={()=>navigate('/marketing-campaigns?state=ready')}>مراجعة الفرص</Button>}/>:null}
   <Card title="الحملات الجارية" extra={<Button onClick={()=>onNavigate('marketing-campaigns')}>كل الحملات</Button>}>
    {active?<Table rowKey="id" dataSource={active} pagination={{pageSize:5,hideOnSinglePage:true}} locale={{emptyText:<Empty description="لا توجد حملات جارية"/>}} columns={[
     {title:'الحملة',dataIndex:'title'},{title:'المتجر',dataIndex:'storeName'},
     {title:'الإبراز',render:(_,c)=>c.eligibleNow?(c.featured?'مميزة':'متاحة للمراجعة'):c.platformOptIn?'غير مؤهلة الآن':'للمتجر فقط'},
     {title:'قبل الترويج',render:(_,c)=>!c.eligibleNow?'—':!results?'النتائج غير متاحة':refunds.has(c.id)?'راجع استردادات آخر 7 أيام':'راجع تغطية التوصيل'},
     {title:'الإجراء',render:(_,c)=><Button type="link" onClick={()=>onNavigate('marketing-campaigns',c.id)}>عرض الحملة</Button>},
    ]}/>:<Typography.Text type="secondary">بيانات الحملات غير متاحة.</Typography.Text>}
   </Card>
   <Card title="نتائج آخر 7 أيام" extra={<Button onClick={()=>onNavigate('marketing-results')}>كل النتائج</Button>}>
    <Typography.Paragraph type="secondary">تُحسب الكوبونات وروابط الحملات المختارة من العميل بصورة مستقلة. لا تثبت النتائج أن الحملة سببت الطلب.</Typography.Paragraph>
    {results?<Table rowKey={r=>r.campaignId+'-'+r.currency} dataSource={results.rows} pagination={{pageSize:5,hideOnSinglePage:true}} columns={[
     {title:'الحملة',render:(_,r)=>campaigns?.find(c=>c.id===r.campaignId)?.title??'#'+r.campaignId},
     {title:'طلبات بالكوبون',dataIndex:'completedOrders'},
     {title:'طلبات مرتبطة بالرابط',dataIndex:'linkedOrders'},
     {title:'صافي إيراد المنصة',render:(_,r)=>r.platformRevenueMinor===null?'غير متاح':formatMoney(r.platformRevenueMinor,r.currency)},
     {title:'قيمة الطلبات',render:(_,r)=>formatMoney(r.salesMinor,r.currency)},
     {title:'قيمة الخصومات',render:(_,r)=>formatMoney(r.discountMinor,r.currency)},
    ]}/>:<Typography.Text type="secondary">النتائج غير متاحة.</Typography.Text>}
   </Card>
  </>}
  <Button loading={loading} onClick={()=>setRevision(n=>n+1)}>تحديث</Button>
 </Space>;
}
