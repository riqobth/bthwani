import {useEffect,useState} from 'react';
import {Alert,Button,Input,Modal,Space,Table,Typography} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import {ServiceError,type productClient,type Session,type StoreSubmission} from '@bthwani/api-client';
import {matchesSearch} from '@bthwani/ui/shared/search-text';
import {StoreAppearanceEditor} from './StoreAppearanceEditor';
import {StoreDiscoveryLocationRead} from './StoreDiscoveryLocationRead';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {StoreSuspensionControls} from './StoreSuspensionControls';
import {StoreOwnershipTransfer} from './StoreOwnershipTransfer';

export function PublishedStoreDirectory({client,session,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [revision,setRevision]=useState(0);
 const [read,setRead]=useState<{client:typeof client;session:Session;revision:number;rows:StoreSubmission[]|null}>();
 const [query,setQuery]=useState('');
 const [appearance,setAppearance]=useState<{client:typeof client;session:Session;row:StoreSubmission}|null>(null);
 const [suspension,setSuspension]=useState<{client:typeof client;session:Session;store:{id:number;name:string}}|null>(null);
 const [transfer,setTransfer]=useState<{client:typeof client;session:Session;store:{id:number;name:string}}|null>(null);
 const transferStore=transfer?.client===client&&transfer.session===session?transfer.store:null;
 const suspensionStore=suspension?.client===client&&suspension.session===session?suspension.store:null;
 const selected=appearance?.client===client&&appearance.session===session?appearance.row:null;
 const current=read?.client===client&&read.session===session&&read.revision===revision?read:undefined;
 useEffect(()=>{
  let live=true;
  void client.operatorPublishedStores(session).then(rows=>{
   if(live)setRead({client,session,revision,rows});
  },error=>{
   if(!live)return;
   setRead({client,session,revision,rows:null});
   setAppearance(null);
   if(error instanceof ServiceError&&(error.status===401||error.status===403)){
    handleScopedError(error);
   }
  });
  return ()=>{live=false};
 },[client,session,revision,handleScopedError]);
 const columns:ColumnsType<StoreSubmission>=[
  {title:'رقم المتجر',dataIndex:'id'},
  {title:'الاسم',dataIndex:'name'},
  {title:'المدينة',dataIndex:'city'},
  {title:'النشاط',dataIndex:'activity'},
  {title:'العنوان',dataIndex:'address'},
  {title:'الإجراءات',render:(_,row)=><Space wrap>
   <Button size="small" onClick={()=>setAppearance({client,session,row})}>مراجعة مظهر المتجر</Button>
   <Button size="small" onClick={()=>setSuspension({client,session,store:{id:row.id,name:row.name}})}>إدارة استقبال الطلبات</Button>
   <Button size="small" onClick={()=>setTransfer({client,session,store:{id:row.id,name:row.name}})}>نقل الملكية</Button>
  </Space>},
 ];
 const rows=current?.rows;
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Title level={4}>المتاجر المنشورة</Typography.Title>
  <Typography.Text type="secondary">تشمل القائمة المتاجر المنشورة عبر روابطها المباشرة، بما فيها غير المعروضة في السوق.</Typography.Text>
  <Space wrap>
   <Input aria-label="البحث في المتاجر المنشورة" placeholder="ابحث بالاسم أو المدينة أو الرقم" allowClear value={query}
    onChange={e=>setQuery(e.target.value)}/>
   <Button loading={!current} onClick={()=>{setAppearance(null);setRevision(n=>n+1)}}>تحديث المتاجر المنشورة</Button>
  </Space>
  {rows===null?<Alert type="warning" showIcon title="تعذّر تحميل المتاجر المنشورة."
   action={<Button onClick={()=>setRevision(n=>n+1)}>إعادة المحاولة</Button>}/>:null}
  <StoreSuspensionControls client={client} session={session} selected={suspensionStore}
   onOpen={store=>setSuspension({client,session,store})} onClose={()=>setSuspension(null)}
   onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
  <StoreOwnershipTransfer client={client} session={session} store={transferStore}
   onClose={()=>setTransfer(null)} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
  <Table<StoreSubmission> rowKey="id" columns={columns} loading={!current} scroll={{x:'max-content'}}
   dataSource={(rows??[]).filter(row=>!query.trim()||matchesSearch(query,[row.id,row.name,row.city,row.activity,row.address]))}
   locale={{emptyText:'لا توجد متاجر منشورة مطابقة.'}}/>
  <Modal open={selected!==null&&!!rows} title="مراجعة مظهر المتجر" footer={null} width={720} destroyOnHidden
   onCancel={()=>setAppearance(null)}>
   {selected&&rows?<Space orientation="vertical" size="middle" style={{width:'100%'}}>
    <StoreDiscoveryLocationRead key={'location-'+selected.id} client={client} session={session} id={selected.id}/>
    <StoreAppearanceEditor key={selected.id} id={selected.id} name={selected.name}
     client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
   </Space>:null}
  </Modal>
 </Space>;
}
