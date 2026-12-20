import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,Modal,Select,Space,Table,Typography} from 'antd';
import {normalizeGTIN,ServiceError,type Session,type SharedCatalogueStore,type SharedCatalogueVariant,type productClient} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type Editor={kind:'create'}|{kind:'variant'|'edit'|'editVariant';row:SharedCatalogueVariant};
type Attribute={key:string;value:string;type:'text'|'number'|'boolean'};
type Fields={title:string;brand:string;label:string;gtin:string;attributes:Attribute[]};

export function SharedCataloguePanel({client,session,onUnauthorized,onForbidden}:Props){
 const [rows,setRows]=useState<SharedCatalogueVariant[]>([]);
 const [query,setQuery]=useState('');
 const [term,setTerm]=useState('');
 const [loading,setLoading]=useState(false);
 const [hasMore,setHasMore]=useState(false);
 const [saving,setSaving]=useState(false);
 const [error,setError]=useState('');
 const [editor,setEditor]=useState<Editor|null>(null);
 const [storeVariant,setStoreVariant]=useState<SharedCatalogueVariant|null>(null);
 const [stores,setStores]=useState<SharedCatalogueStore[]>([]);
 const [storeLoading,setStoreLoading]=useState(false);
 const [storeMore,setStoreMore]=useState(false);
 const [form]=Form.useForm<Fields>();
 const generation=useRef(0);
 const savingRef=useRef(false);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&e.status===401){onUnauthorized();return}
  if(e instanceof ServiceError&&e.status===403){onForbidden();return}
  setError(e instanceof ServiceError&&e.status===409?'تعارضت البيانات. حدّث القائمة وراجع المنتج أو الباركود.':'تعذر تأكيد العملية. حدّث القائمة قبل إعادة الحفظ.');
 },[onUnauthorized,onForbidden]);
 const load=useCallback(async(search:string,after=0)=>{
  const g=++generation.current;setLoading(true);setError('');
  try{
   const data=await client.operatorSharedCatalogue(session,search,after);
   if(g!==generation.current)return;
   setRows(old=>after?[...old,...data]:data);setTerm(search);setHasMore(data.length===50);
  }catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setLoading(false)}
 },[client,session,report]);
 useEffect(()=>{void load('');return()=>{generation.current++}},[load]);
 function open(next:Editor){
  setError('');form.resetFields();
  const row=next.kind==='create'?null:next.row;
  form.setFieldsValue({title:row?.title??'',brand:row?.brand??'',label:next.kind==='editVariant'?row?.label??'':'',
   gtin:next.kind==='editVariant'?row?.gtin??'':'',attributes:next.kind==='editVariant'&&row?
    Object.entries(row.attributes).map(([key,value])=>({key,value:String(value),type:typeof value==='number'?'number':typeof value==='boolean'?'boolean':'text'})):[]});
  setEditor(next);
 }
 async function showStores(row:SharedCatalogueVariant,after=0){
  const g=++generation.current;setStoreVariant(row);setStoreLoading(true);setError('');
  if(!after)setStores([]);
  try{
   const data=await client.operatorSharedVariantStores(session,row.variantId,after);
   if(g!==generation.current)return;
   setStores(old=>after?[...old,...data]:data);setStoreMore(data.length===50);
  }catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setStoreLoading(false)}
 }
 async function save(){
  if(!editor||savingRef.current)return;
  let fields:Fields;
  try{fields=await form.validateFields()}catch{return}
  let attrs:Record<string,string|number|boolean>={};
  let gtin='';
  if(editor.kind!=='edit'){
   try{
    for(const entry of fields.attributes??[]){
     const key=entry.key?.trim(),value=entry.value??'';
     if(!key||Object.hasOwn(attrs,key))throw Error();
     if(entry.type==='number'){if(!value.trim()||!Number.isFinite(Number(value)))throw Error();attrs[key]=Number(value)}
     else if(entry.type==='boolean'){if(value!=='true'&&value!=='false')throw Error();attrs[key]=value==='true'}
     else attrs[key]=value;
    }
    gtin=fields.gtin?normalizeGTIN(fields.gtin)??'':'';
    if(fields.gtin&&!gtin)throw Error();
   }catch{setError('تحقق من الباركود والخصائص. استخدم أسماء فريدة وقيمًا توافق نوع الخاصية.');return}
  }
  savingRef.current=true;setSaving(true);setError('');
  try{
   if(editor.kind==='edit')await client.updateOperatorSharedProduct(session,editor.row.productId,{title:fields.title.trim(),brand:fields.brand.trim(),revision:editor.row.revision});
   else if(editor.kind==='editVariant')await client.updateOperatorSharedVariant(session,editor.row.variantId,{label:fields.label.trim(),gtin,attributes:attrs,revision:editor.row.revision});
   else{
    const input={title:fields.title.trim(),brand:fields.brand.trim(),label:fields.label.trim(),gtin,attributes:attrs};
    if(editor.kind==='create')await client.createOperatorSharedProduct(session,input);
    else await client.addOperatorSharedVariant(session,editor.row.productId,{...input,revision:editor.row.revision});
   }
   setEditor(null);await load(term);
  }catch(e){report(e)}finally{savingRef.current=false;setSaving(false)}
 }
 return <Card title="الكتالوج المشترك" extra={<Button type="primary" onClick={()=>open({kind:'create'})}>إضافة منتج</Button>}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">تُدار هوية المنتج ومتغيراته هنا. يحدد كل متجر سعره ومخزونه وعروضه.</Typography.Text>
   <Input.Search aria-label="البحث في الكتالوج المشترك" placeholder="الاسم أو العلامة أو الباركود" value={query} onChange={e=>setQuery(e.target.value)} onSearch={v=>void load(v.trim())} enterButton="بحث"/>
   {error&&!editor?<Alert type="warning" title={error} showIcon/>:null}
   <Table rowKey="variantId" loading={loading} dataSource={rows} pagination={{pageSize:20}} columns={[
    {title:'المنتج',render:(_,r)=> <Space orientation="vertical" size={0}><Typography.Text strong>{r.title}</Typography.Text><Typography.Text type="secondary">{r.brand||'بدون علامة'}</Typography.Text></Space>},
    {title:'المتغير',dataIndex:'label'},
    {title:'الباركود',dataIndex:'gtin',render:v=>v||'—'},
    {title:'إجراءات',render:(_,r)=><Space wrap><Button onClick={()=>open({kind:'edit',row:r})}>تعديل المنتج</Button><Button onClick={()=>open({kind:'editVariant',row:r})}>تعديل المتغير</Button><Button onClick={()=>open({kind:'variant',row:r})}>إضافة متغير</Button><Button onClick={()=>void showStores(r)}>المتاجر المرتبطة</Button></Space>},
   ]}/>
   {hasMore&&rows.length>0?<Button loading={loading} onClick={()=>void load(term,rows[rows.length-1]!.variantId)}>تحميل المزيد</Button>:null}
  </Space>
  <Modal open={!!storeVariant} title={'المتاجر المرتبطة'+(storeVariant?' · '+storeVariant.title+' · '+storeVariant.label:'')}
   onCancel={()=>{generation.current++;setStoreVariant(null);setError('')}} footer={<Button onClick={()=>{generation.current++;setStoreVariant(null);setError('')}}>إغلاق</Button>}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Table rowKey="storeId" loading={storeLoading} dataSource={stores} pagination={{pageSize:15}} columns={[
    {title:'المتجر',dataIndex:'name'},{title:'الرقم',dataIndex:'storeId'},
   ]}/>
   {storeMore&&storeVariant&&stores.length>0?<Button loading={storeLoading} onClick={()=>void showStores(storeVariant,stores[stores.length-1]!.storeId)}>تحميل المزيد</Button>:null}
  </Modal>
  <Modal open={!!editor} title={editor?.kind==='edit'?'تعديل هوية المنتج':editor?.kind==='editVariant'?'تعديل المتغير':editor?.kind==='variant'?'إضافة متغير':'إضافة منتج مشترك'} okText="حفظ" cancelText="إلغاء" onCancel={()=>{if(!saving)setEditor(null)}} onOk={()=>void save()} confirmLoading={saving} destroyOnHidden>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {editor?.kind==='edit'?<Alert type="info" title="سيظهر الاسم والعلامة المحدثان في جميع المتاجر المرتبطة." showIcon/>:null}
   <Form form={form} layout="vertical">
    {editor?.kind!=='editVariant'?<>
     <Form.Item name="title" label="اسم المنتج" rules={[{required:true,max:120}]}><Input disabled={editor?.kind==='variant'}/></Form.Item>
     <Form.Item name="brand" label="العلامة التجارية" rules={[{max:120}]}><Input disabled={editor?.kind==='variant'}/></Form.Item>
    </>:null}
    {editor?.kind!=='edit'?<>
     <Form.Item name="label" label="اسم المتغير" rules={[{required:true,max:120}]}><Input placeholder="مثال 1 لتر"/></Form.Item>
     <Form.Item name="gtin" label="الباركود"><Input/></Form.Item>
     <Form.List name="attributes">{(fields,{add,remove})=><Space orientation="vertical" style={{width:'100%'}}>
      {fields.map(field=><Space key={field.key} align="baseline" wrap>
       <Form.Item name={[field.name,'key']} rules={[{required:true}]}><Input aria-label="اسم الخاصية" placeholder="اسم الخاصية"/></Form.Item>
       <Form.Item name={[field.name,'type']}><Select aria-label="نوع الخاصية" style={{width:100}} options={[{value:'text',label:'نص'},{value:'number',label:'رقم'},{value:'boolean',label:'منطقي'}]}/></Form.Item>
       <Form.Item name={[field.name,'value']}><Input aria-label="قيمة الخاصية" placeholder="القيمة"/></Form.Item>
       <Button onClick={()=>remove(field.name)}>حذف</Button>
      </Space>)}
      <Button onClick={()=>add({key:'',value:'',type:'text'})}>إضافة خاصية</Button>
     </Space>}</Form.List>
    </>:null}
   </Form>
  </Modal>
 </Card>;
}
