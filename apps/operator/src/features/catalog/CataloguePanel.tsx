import {ProductContentEditor} from './identity/ProductContentEditor';
import {ProductReportsPanel} from './ProductReportsPanel';
import {ProductCategorySelect} from './categories/ProductCategorySelect';
import {categoryOptions,suggestCategories} from './categories/catalogue-category-suggestions';
import {ProductCategoriesPanel} from './categories/ProductCategoriesPanel';
import {ProductCategoryRequestsPanel} from './categories/ProductCategoryRequestsPanel';
import {CatalogueProposalsPanel} from './proposals/CatalogueProposalsPanel';
import {CatalogueImport} from './imports/CatalogueImport';
import {VariantImageEditor} from './identity/VariantImageEditor';
import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,Modal,Select,Space,Table,Tabs,Typography} from 'antd';
import {normalizeGTIN,ServiceError,productCategoryTree,type ProductCategory,type CatalogueProductInput,type Session,type CatalogueStore,type CatalogueVariant,type ProductReportSnapshot,type CatalogueReviewMatch,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type Editor={kind:'create'}|{kind:'variant'|'edit'|'editVariant';row:CatalogueVariant};
type Attribute={key:string;value:string;type:'text'|'number'|'boolean'};
type Fields={title:string;brand:string;label:string;gtin:string;attributes:Attribute[];categoryId:number|null};

export function CataloguePanel({client,session,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<CatalogueVariant[]>([]);
 const [activeTab,setActiveTab]=useState('products');
 const [categories,setCategories]=useState<ProductCategory[]|null>(null);
 const [categoryRefresh,setCategoryRefresh]=useState(0);
 const [createUncertain,setCreateUncertain]=useState(false);
 const pendingCreate=useRef<CatalogueProductInput|null>(null);
 const [query,setQuery]=useState('');
 const [term,setTerm]=useState('');
 const [loading,setLoading]=useState(false);
 const [hasMore,setHasMore]=useState(false);
 const [saving,setSaving]=useState(false);
 const [matches,setMatches]=useState<CatalogueReviewMatch[]|null>(null);
 const [reviewing,setReviewing]=useState(false);
 const reviewGeneration=useRef(0);
 const [categoryNotice,setCategoryNotice]=useState('');
 const [error,setError]=useState('');
 const [editor,setEditor]=useState<Editor|null>(null);
 const [categoryTarget,setCategoryTarget]=useState<CatalogueVariant|null>(null);
 const [proposalVersion,setProposalVersion]=useState(0);
 const [contentVariant,setContentVariant]=useState<CatalogueVariant|null>(null);
 const [imageVariant,setImageVariant]=useState<CatalogueVariant|null>(null);
 const [storeVariant,setStoreVariant]=useState<CatalogueVariant|null>(null);
 const [stores,setStores]=useState<CatalogueStore[]>([]);
 const [storeLoading,setStoreLoading]=useState(false);
 const [storeMore,setStoreMore]=useState(false);
 const [form]=Form.useForm<Fields>();
 const watchedTitle=Form.useWatch('title',form);
 const suggestions=editor?.kind==='create'&&watchedTitle?suggestCategories(watchedTitle,categoryOptions(categories)):[];
 const generation=useRef(0);
 const savingRef=useRef(false);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setRows([]);setEditor(null);setStoreVariant(null);setImageVariant(null);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية إدارة الكتالوج لهذا الحساب.');
   return;
  }
  setError(e instanceof ServiceError&&e.status===409?'تعارضت البيانات. حدّث القائمة وراجع المنتج أو الباركود.':'تعذر تأكيد العملية. حدّث القائمة قبل إعادة الحفظ.');
 },[handleScopedError]);
 const load=useCallback(async(search:string,after=0)=>{
  const g=++generation.current;setLoading(true);setError('');
  try{
   const data=await client.operatorCatalogue(session,search,after);
   if(g!==generation.current)return;
   setRows(old=>after?[...old,...data]:data);setTerm(search);setHasMore(data.length===50);
  }catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setLoading(false)}
 },[client,session,report]);
 useEffect(()=>{void load('');return()=>{generation.current++}},[load]);
 function open(next:Editor){
  reviewGeneration.current++;setMatches(null);setReviewing(false);
  setError('');setCreateUncertain(false);form.resetFields();
  const row=next.kind==='create'?null:next.row;
  form.setFieldsValue({title:row?.title??'',brand:row?.brand??'',label:next.kind==='editVariant'?row?.label??'':'',
   gtin:next.kind==='editVariant'?row?.gtin??'':'',categoryId:null,attributes:next.kind==='editVariant'&&row?
    Object.entries(row.attributes).map(([key,value])=>({key,value:String(value),type:typeof value==='number'?'number':typeof value==='boolean'?'boolean':'text'})):[]});
  setEditor(next);
 }
 async function showStores(row:CatalogueVariant,after=0){
  const g=++generation.current;setStoreVariant(row);setStoreLoading(true);setError('');
  if(!after)setStores([]);
  try{
   const data=await client.operatorVariantStores(session,row.variantId,after);
   if(g!==generation.current)return;
   setStores(old=>after?[...old,...data]:data);setStoreMore(data.length===50);
  }catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setStoreLoading(false)}
 }
 function invalidateReview(){
  reviewGeneration.current++;setMatches(null);setReviewing(false);
 }
 async function review(){
  if(!editor)return;
  const values=form.getFieldsValue(true);
  const title=(editor.kind==='editVariant'?editor.row.title:values.title??'').trim();
  const brand=(editor.kind==='editVariant'?editor.row.brand:values.brand??'').trim();
  const label=(editor.kind==='edit'?'':values.label??'').trim();
  const raw=editor.kind==='edit'?'':values.gtin??'';
  const gtin=raw?normalizeGTIN(raw):'';
  if(!title||gtin===null){setError('أدخل اسم المنتج وباركودًا صالحًا إن وجد.');return}
  const g=++reviewGeneration.current;setReviewing(true);setError('');setMatches(null);
  try{
   const result=await client.reviewOperatorCatalogue(session,{title,brand,label,gtin,excluded:editor.kind==='editVariant'?editor.row.variantId:0});
   if(g===reviewGeneration.current)setMatches(result.filter(x=>editor.kind!=='edit'||x.variant.productId!==editor.row.productId));
  }catch(e){if(g===reviewGeneration.current)report(e)}
  finally{if(g===reviewGeneration.current)setReviewing(false)}
 }
 async function save(){
  if(!editor||savingRef.current)return;
  let fields:Fields;
  try{fields=await form.validateFields()}catch{return}
  const attrs:Record<string,string|number|boolean>={};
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
   if(editor.kind==='edit')await client.updateOperatorPublicProduct(session,editor.row.productId,{title:fields.title.trim(),brand:fields.brand.trim(),revision:editor.row.revision});
   else if(editor.kind==='editVariant')await client.updateOperatorVariant(session,editor.row.variantId,{label:fields.label.trim(),gtin,attributes:attrs,revision:editor.row.revision});
   else{
    const input={title:fields.title.trim(),brand:fields.brand.trim(),label:fields.label.trim(),gtin,attributes:attrs};
    if(editor.kind==='create'){
     if(!pendingCreate.current){
      if(!fields.categoryId||!globalThis.crypto?.randomUUID)throw new ServiceError(400);
      pendingCreate.current={...input,categoryId:fields.categoryId,requestId:globalThis.crypto.randomUUID()};
     }
     await client.createOperatorPublicProduct(session,pendingCreate.current);
     pendingCreate.current=null;setCreateUncertain(false);
    }else await client.addOperatorVariant(session,editor.row.productId,{...input,revision:editor.row.revision});
   }
   setEditor(null);await load(term);
  }catch(e){
   if(editor.kind==='create'&&pendingCreate.current){
    if(e instanceof ServiceError&&[400,401,403,409].includes(e.status)){pendingCreate.current=null;setCreateUncertain(false)}
    else {setCreateUncertain(true);setError('لم تتأكد نتيجة الإنشاء. أعد المحاولة بالمرجع نفسه.');return}
   }
   report(e)
  }finally{savingRef.current=false;setSaving(false)}
 }
 async function editReportedProduct(snapshot:ProductReportSnapshot){
  if(snapshot.scopeStoreId!==null)throw new ServiceError(403);
  let after=0;
  for(;;){
   const page=await client.operatorCatalogue(session,snapshot.title,after);
   const row=page.find(v=>v.productId===snapshot.productId&&v.variantId===snapshot.variantId);
   if(row){
    setActiveTab('products');setQuery(snapshot.title);void load(snapshot.title);
    open({kind:'edit',row});return;
   }
   const last=page.at(-1);
   if(page.length<50||!last||last.variantId<=after)throw new ServiceError(404);
   after=last.variantId;
  }
 }
 const paths=new Map(productCategoryTree(categories??[]).map(({category,path})=>[category.id,{path,active:category.active}]));
 const products=<Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Space wrap><Button type="primary" disabled={!categories?.some(c=>c.active)} onClick={()=>open({kind:'create'})}>إضافة منتج</Button>
    <CatalogueImport client={client} session={session} categories={categories} onChanged={()=>load(term)}/></Space>
   <Typography.Text type="secondary">تُدار هوية المنتج ومتغيراته هنا. يحدد كل متجر سعره ومخزونه وعروضه.</Typography.Text>
   <Input.Search aria-label="البحث في المنتجات المتاحة للمتاجر" placeholder="الاسم أو العلامة أو الباركود" value={query} onChange={e=>setQuery(e.target.value)} onSearch={v=>void load(v.trim())} enterButton="بحث"/>
   {error&&!editor?<Alert type="warning" title={error} showIcon/>:null}
   <Table rowKey="variantId" loading={loading} dataSource={rows} pagination={{pageSize:20}} columns={[
    {title:'المنتج',render:(_,r)=> <Space orientation="vertical" size={0}><Typography.Text strong>{r.title}</Typography.Text><Typography.Text type="secondary">{r.brand||'بدون علامة'}</Typography.Text></Space>},
    {title:'التصنيف',render:(_,r)=>{
     const category=r.categoryId?paths.get(r.categoryId):undefined;
     return categories===null?'جارٍ تحميل التصنيف…':category?category.path+(category.active?'':' · متوقف'):<Typography.Text type="warning">غير مصنف</Typography.Text>
    }},
    {title:'المتغير',dataIndex:'label'},
    {title:'الباركود',dataIndex:'gtin',render:v=>v||'—'},
    {title:'إجراءات',render:(_,r)=><Space wrap><Button onClick={()=>setCategoryTarget(r)}>تصنيف المنتج</Button><Button onClick={()=>open({kind:'edit',row:r})}>تعديل المنتج</Button><Button onClick={()=>setContentVariant(r)}>الأسماء والأوصاف</Button><Button onClick={()=>open({kind:'editVariant',row:r})}>تعديل المتغير</Button><Button onClick={()=>open({kind:'variant',row:r})}>إضافة متغير</Button><Button onClick={()=>setImageVariant(r)}>صورة المتغير</Button><Button onClick={()=>void showStores(r)}>المتاجر المرتبطة</Button></Space>},
   ]}/>
   {hasMore&&rows.length>0?<Button loading={loading} onClick={()=>{const last=rows.at(-1);if(last)void load(term,last.variantId);}}>تحميل المزيد</Button>:null}
  </Space>;
 return <Card title="كتالوج المنتجات">
  {categoryNotice?<Alert type="info" title={categoryNotice} closable={{onClose:()=>setCategoryNotice('')}} showIcon/>:null}
  <Tabs activeKey={activeTab} onChange={setActiveTab} items={[
   {key:'products',label:'المنتجات',children:products},
   {key:'categories',label:'التصنيفات',forceRender:true,children:<ProductCategoriesPanel key={categoryRefresh} client={client} session={session} target={categoryTarget} onTarget={setCategoryTarget}
   onCategories={setCategories} onNotice={setCategoryNotice}
   onChanged={async()=>{setProposalVersion(v=>v+1);await load(term)}} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
   {key:'proposals',label:'اقتراحات المنتجات',children:<CatalogueProposalsPanel key={proposalVersion} client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}
    onProduct={v=>open({kind:'edit',row:v})} onManage={v=>open({kind:'editVariant',row:v})}
    onImage={setImageVariant} onCategory={setCategoryTarget}/>},
   {key:'reports',label:'بلاغات بيانات المنتجات',children:<ProductReportsPanel client={client} session={session}
    onUnauthorized={onUnauthorized} onForbidden={onForbidden} onEdit={editReportedProduct}/>},
   {key:'requests',label:'طلبات التصنيف',children:<ProductCategoryRequestsPanel client={client} session={session} onChanged={async()=>{setCategoryRefresh(n=>n+1);await load(term)}}
    onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>}
  ]}/>
  <Modal open={!!contentVariant} title="أسماء المنتج وأوصافه" onCancel={()=>{setContentVariant(null);void load(term)}}
   footer={null} destroyOnHidden>
   {contentVariant?<ProductContentEditor key={contentVariant.productId} row={contentVariant} client={client} session={session}
    onSaved={()=>{setContentVariant(null);void load(term)}}/>:null}
  </Modal>
  <Modal open={!!imageVariant} title={imageVariant?'صورة '+imageVariant.title+' · '+imageVariant.label:'صورة المتغير'} onCancel={()=>setImageVariant(null)} footer={<Button onClick={()=>setImageVariant(null)}>إغلاق</Button>} destroyOnHidden>
   {imageVariant?<VariantImageEditor key={imageVariant.variantId} client={client} session={session} variantId={imageVariant.variantId}
    readOnly={imageVariant.scopeStoreId!==null}/>:null}
  </Modal>
  <Modal open={!!storeVariant} title={'المتاجر المرتبطة'+(storeVariant?' · '+storeVariant.title+' · '+storeVariant.label:'')}
   onCancel={()=>{generation.current++;setStoreVariant(null);setError('')}} footer={<Button onClick={()=>{generation.current++;setStoreVariant(null);setError('')}}>إغلاق</Button>}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Table rowKey="storeId" loading={storeLoading} dataSource={stores} pagination={{pageSize:15}} columns={[
    {title:'المتجر',dataIndex:'name'},{title:'الرقم',dataIndex:'storeId'},
   ]}/>
   {storeMore&&storeVariant&&stores.length>0?<Button loading={storeLoading} onClick={()=>{const last=stores.at(-1);if(last)void showStores(storeVariant,last.storeId);}}>تحميل المزيد</Button>:null}
  </Modal>
  <Modal open={!!editor} title={editor?.kind==='edit'?'تعديل هوية المنتج':editor?.kind==='editVariant'?'تعديل المتغير':editor?.kind==='variant'?'إضافة متغير':'إضافة منتج متاح للمتاجر'} okText={createUncertain?'إعادة الحفظ بالمرجع نفسه':'حفظ'} cancelText="إلغاء" cancelButtonProps={{disabled:createUncertain||saving}} onCancel={()=>{if(!saving&&!createUncertain){invalidateReview();setEditor(null)}}} onOk={()=>void save()} confirmLoading={saving} closable={!createUncertain} mask={{closable:!createUncertain}} destroyOnHidden>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {editor?.kind==='edit'?<Alert type="info" title="سيظهر الاسم والعلامة المحدثان في جميع المتاجر المرتبطة." showIcon/>:null}
   <Form name="operatorCatalogueProduct" form={form} layout="vertical" disabled={createUncertain} onValuesChange={()=>{invalidateReview();setError('')}}>
    {editor?.kind!=='editVariant'?<>
     <Form.Item name="title" label="اسم المنتج" rules={[{required:true,max:120}]}><Input disabled={editor?.kind==='variant'}/></Form.Item>
     <Form.Item name="brand" label="العلامة التجارية" rules={[{max:120}]}><Input disabled={editor?.kind==='variant'}/></Form.Item>
    </>:null}
    {editor?.kind==='create'?<Form.Item name="categoryId" label="تصنيف المنتج من المنصة" rules={[{required:true,message:'اختر تصنيف المنتج'}]}>
     <ProductCategorySelect categories={categories} disabled={createUncertain}/>
    </Form.Item>:null}
    {suggestions.length>0&&!createUncertain?<Space wrap style={{marginBottom:16}}>
     <Typography.Text type="secondary">تصنيفات مقترحة</Typography.Text>
     {suggestions.map(({option})=><Button size="small" key={option.id}
      onClick={()=>{form.setFieldValue('categoryId',option.id);invalidateReview()}}>{option.path}</Button>)}
    </Space>:null}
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
   <Space orientation="vertical" style={{width:'100%'}}>
    {(editor?.kind==='create'||(editor&&editor.row.scopeStoreId==null))?<Button loading={reviewing} onClick={()=>void review()}>مراجعة المطابقات</Button>:null}
    {matches!==null?matches.length===0?<Alert type="success" title="لا توجد مطابقات في المنتجات المتاحة للمتاجر." showIcon/>:
     <><Alert type="warning" title="راجع الهويات الموجودة قبل الحفظ." description={matches.length===50?'تظهر أول 50 نتيجة. استخدم البحث في الكتالوج لمراجعة المزيد.':undefined} showIcon/>
      <Table rowKey="variantId" size="small" pagination={{pageSize:5}} dataSource={matches.map(x=>({...x.variant,reason:x.reason}))} columns={[
       {title:'المنتج',render:(_,r)=>r.title+' · '+r.label},
       {title:'العلامة',dataIndex:'brand'},
       {title:'سبب المطابقة',dataIndex:'reason',render:(v:string)=>v==='gtin'?'باركود مستخدم':v==='variant'?'اسم ومتغير مطابقان':'اسم وعلامة متطابقان'},
       {title:'الباركود',dataIndex:'gtin',render:v=>v||'—'},
      ]}/></>:null}
   </Space>
  </Modal>
 </Card>;
}
