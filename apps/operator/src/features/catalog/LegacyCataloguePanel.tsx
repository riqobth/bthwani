import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Modal,Space,Table,Typography} from 'antd';
import {normalizeGTIN,ServiceError,type OperatorLegacyCatalogueItem,type Session,type SharedCatalogueVariant,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function LegacyCataloguePanel({client,session,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<OperatorLegacyCatalogueItem[]>([]);
 const [loading,setLoading]=useState(false);
 const [more,setMore]=useState(false);
 const [current,setCurrent]=useState<OperatorLegacyCatalogueItem|null>(null);
 const [query,setQuery]=useState('');
 const [options,setOptions]=useState<SharedCatalogueVariant[]>([]);
 const [selected,setSelected]=useState<SharedCatalogueVariant|null>(null);
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setRows([]);setCurrent(null);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية عرض أو ربط الهويات السابقة لهذا الحساب.');
   return;
  }
  setError(e instanceof ServiceError&&e.status===409?'تغير الصنف أو تعارض الباركود. حدّث القائمة وراجع الربط.':'تعذر تأكيد العملية. حدّث القائمة قبل إعادة المحاولة.');
 },[handleScopedError]);
 const load=useCallback(async(after=0)=>{
  const g=++generation.current;setLoading(true);setError('');
  try{const data=await client.operatorLegacyCatalogue(session,after);
   if(g===generation.current){setRows(old=>after?[...old,...data]:data);setMore(data.length===50)}}
  catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setLoading(false)}
 },[client,session,report]);
 useEffect(()=>{void load();return()=>{generation.current++}},[load]);
 async function search(value:string){
  if(busy)return;
  setBusy(true);setError('');setSelected(null);setOptions([]);
  try{setOptions(await client.operatorSharedCatalogue(session,normalizeGTIN(value)??value.trim()))}
  catch(e){report(e)}finally{setBusy(false)}
 }
 function open(row:OperatorLegacyCatalogueItem){
  setCurrent(row);setQuery(row.gtin||row.title);setOptions([]);setSelected(null);setError('');
 }
 async function link(){
  if(!current||!selected||busy)return;
  setBusy(true);setError('');
  try{await client.operatorLinkSharedIdentity(session,current.storeId,current.itemId,selected.variantId,current.revision);
   setCurrent(null);await load()}
  catch(e){report(e)}finally{setBusy(false)}
 }
 return <Card title="هويات المتاجر السابقة" extra={<Button loading={loading} onClick={()=>void load()}>تحديث</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text type="secondary">راجع كل هوية واختر المتغير المشترك المطابق. يبقى سعر المتجر ومخزونه وطلباته محفوظة.</Typography.Text>
   {error&&!current?<Alert type="warning" title={error}/>:null}
   <Table rowKey="itemId" loading={loading} dataSource={rows} pagination={{pageSize:20}} columns={[
    {title:'المتجر',dataIndex:'storeName'},{title:'الصنف',dataIndex:'title'},{title:'الباركود',dataIndex:'gtin',render:v=>v||'—'},
    {title:'إجراء',render:(_,row)=><Button onClick={()=>open(row)}>مراجعة الربط</Button>},
   ]}/>
   {more&&rows.length?<Button loading={loading} onClick={()=>{const last=rows.at(-1);if(last)void load(last.itemId);}}>تحميل المزيد</Button>:null}
  </Space>
  <Modal open={!!current} title="مراجعة ربط الهوية" onCancel={()=>{if(!busy)setCurrent(null)}}
   onOk={()=>void link()} okText="تأكيد الربط" cancelText="إلغاء" confirmLoading={busy}
   okButtonProps={{disabled:!selected||busy,'aria-label':'تأكيد الربط'}} destroyOnHidden>
   {current?<Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text strong>{current.storeName} · {current.title}</Typography.Text>
    <Input.Search value={query} onChange={e=>{setQuery(e.target.value);setSelected(null);setOptions([])}} onSearch={v=>void search(v)} enterButton="بحث"/>
    {error?<Alert type="warning" title={error}/>:null}
    {options.map(row=><Button key={row.variantId} type={selected?.variantId===row.variantId?'primary':'default'} onClick={()=>setSelected(row)}>
     {row.title} · {row.brand} · {row.label} · {row.gtin||'—'}
    </Button>)}
    {selected?<Alert type="warning" title="سيظهر اسم الهوية المشتركة في عروض الصنف المرتبطة. تحقق من تطابق المنتج والعبوة."/>:null}
   </Space>:null}
  </Modal>
 </Card>;
}
