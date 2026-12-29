import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Table,Tag} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import {formatMoney,ServiceError,type CodDiscrepancy,type ProductClient,type Session} from '@bthwani/api-client';
import {CodReferralPanel} from './CodReferralPanel';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

export function CodDiscrepanciesPanel({client,session,onUnauthorized,onForbidden,onOpenOrder}:{
 client:ProductClient;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;onOpenOrder?:(id:number)=>void;
}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [selected,setSelected]=useState<number>();
 const [rows,setRows]=useState<CodDiscrepancy[]>([]);
 const [loading,setLoading]=useState(false);
 const [more,setMore]=useState(false);
 const [error,setError]=useState('');
 const [request,setRequest]=useState<{before?:number}>({});
 useEffect(()=>{
  let live=true;const before=request.before;
  setLoading(true);setError('');
  async function load(){
  try{
   const page=await client.operatorCodDiscrepancies(session,before);
   if(!live)return;
   setRows(prev=>before===undefined?page:[...prev,...page]);
   setMore(page.length===200);
  }catch(e){
   if(!live)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){setRows([]);handle(e)}
   setError('تعذّر تحميل فروق النقد. حدّث القائمة للمحاولة مجددًا.');
  }finally{if(live)setLoading(false)}
  }
  void load();return ()=>{live=false};
 },[client,session,request,handle]);
 const columns:ColumnsType<CodDiscrepancy>=[
  {title:'الطلب',dataIndex:'orderId',render:(id:number)=>onOpenOrder?
   <Button type="link" onClick={()=>onOpenOrder(id)}>{`#${id}`}</Button>:`#${id}`},
  {title:'الكابتن',dataIndex:'captainPersonId',render:(id:number)=>`#${id}`},
  {title:'المتجر',dataIndex:'storeId',render:(id:number)=>`#${id}`},
  {title:'المستحق',render:(_,r)=>formatMoney(r.expectedMinor,r.currency)},
  {title:'الصافي الفعلي',render:(_,r)=>formatMoney(r.netCashMinor,r.currency)},
  {title:'الفرق',render:(_,r)=>formatMoney(r.differenceMinor,r.currency)},
  {title:'الحالة',render:()=> <Tag color="warning">قيد مراجعة الدعم والمالية</Tag>},
  {title:'الإحالة',render:(_,r)=><Button onClick={()=>setSelected(r.orderId)}>مراجعة الإحالة</Button>},
 ];
 return <Card title="فروق النقد عند الاستلام" extra={<Button loading={loading} onClick={()=>setRequest({})}>تحديث</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   <Alert type="info" showIcon title="تحتاج الفروق إلى مراجعة الدعم والمالية. لم يُسجّل قيد تسوية تلقائي."/>
   {error?<Alert type="error" showIcon title={error}/>:null}
   <Table<CodDiscrepancy> rowKey="orderId" columns={columns} dataSource={rows} loading={loading}
    pagination={{pageSize:10,hideOnSinglePage:true,showSizeChanger:false}} scroll={{x:'max-content'}}/>
   {selected!==undefined?<CodReferralPanel key={selected} client={client} session={session} id={selected} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
   {more&&rows.length?<Button disabled={loading} onClick={()=>setRequest({before:rows.at(-1)?.orderId})}>تحميل المزيد</Button>:null}
  </Space>
 </Card>;
}
