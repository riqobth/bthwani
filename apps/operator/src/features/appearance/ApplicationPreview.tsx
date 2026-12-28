import {useCallback,useEffect,useMemo,useRef,useState} from 'react';
import {Alert,Button,Segmented,Select,Space,Typography} from 'antd';
import {parseAppearancePreview,previewMessage,previewReady,type AppearancePreview,type PreviewBanner} from '@bthwani/ui/shared/appearance-preview';
import type {AppearanceApp,StoreAppearance} from '@bthwani/api-client';

const screens:Record<AppearanceApp,{value:string;label:string}[]>={
 customer:[
  {value:'/',label:'الرئيسية'},{value:'/?browse=1',label:'المتاجر'},{value:'/?favorites=1',label:'المفضلة'},
  {value:'/?orders=1',label:'الطلبات'},{value:'/?cart=1',label:'السلة'},{value:'/?account=1',label:'الحساب'},
  {value:'/?support=1',label:'الدعم'},{value:'/?parcels=1',label:'وصل لي'},{value:'/?rides=1',label:'الرحلات'},
 ],
 merchant:[
  {value:'/',label:'نظرة عامة'},{value:'/?section=orders',label:'الطلبات'},
  {value:'/?section=catalog',label:'المنتجات والمخزون'},{value:'/?section=store',label:'إعدادات المتجر'},
  {value:'/?section=promotions',label:'العروض والكوبونات'},{value:'/?section=finance',label:'الاتفاقيات والمالية'},
  {value:'/?section=staff',label:'الموظفون'},{value:'/?section=captains',label:'الكباتن'},
 ],
 captain:[
  {value:'/',label:'المهمات'},{value:'/?page=rides',label:'الرحلات'},{value:'/?page=parcels',label:'وصل لي'},
  {value:'/?page=cod',label:'العهدة'},{value:'/?page=earnings',label:'الأرباح'},{value:'/?page=payout',label:'سحب الأرباح'},{value:'/?page=history',label:'السجل'},
  {value:'/?page=vehicle',label:'المركبة'},{value:'/?page=account',label:'الحساب'},
 ],
 operator:[
  {value:'/overview',label:'مركز العمليات'},{value:'/analytics',label:'التحليلات'},{value:'/stores',label:'مراجعة المتاجر'},
  {value:'/promotions',label:'العروض والكوبونات'},{value:'/content-banners',label:'لافتات الواجهة'},
  {value:'/content-reviews',label:'مراجعات المتاجر'},{value:'/merchants',label:'إدارة التجار'},
  {value:'/support',label:'دعم الطلبات'},{value:'/captains',label:'إدارة الكباتن'},{value:'/fleet',label:'الأسطول والمركبات'},
  {value:'/logistics',label:'وصل لي'},{value:'/mobility',label:'نقل الركاب'},
  {value:'/geography',label:'المدن ومناطق الخدمة'},{value:'/policies',label:'مركز السياسات'},
  {value:'/wallets',label:'مطابقة شحن المحافظ'},{value:'/payouts',label:'سحب المستحقات'},{value:'/captain-payouts',label:'سحب أرباح الكباتن'},{value:'/wallet-changes',label:'مراجعة تغيير المحافظ'},{value:'/merchant-wallet-changes',label:'مراجعة تغيير محافظ التجار'},{value:'/captain-wallet-changes',label:'مراجعة تغيير محافظ الكباتن'},{value:'/ledger',label:'دفتر الأستاذ'},{value:'/captain-pay',label:'أجور الكباتن'},
  {value:'/return-payment-evidence',label:'أدلة دفع المرتجعات'},{value:'/security',label:'أمان الحساب'},
 ],
};
const sizes={desktop:{width:1280,height:800},tablet:{width:768,height:1024},mobile:{width:390,height:844}};
type Size=keyof typeof sizes;
function appOrigin(app:AppearanceApp):string|null{
 const configured=import.meta.env['VITE_APPEARANCE_'+app.toUpperCase()+'_URL'] as string|undefined;
 if(configured){
  try{const u=new URL(configured);return u.origin===configured&&(u.protocol==='https:'||(u.protocol==='http:'&&u.hostname.endsWith('.localhost')))?u.origin:null}catch{return null}
 }
 const u=new URL(window.location.origin);
 if(!u.hostname.endsWith('.localhost'))return app==='operator'?u.origin:null;
 u.hostname=app+'.localhost';return u.origin;
}
export function ApplicationPreview({app,value,banner,store,storeId,storeName,published,publishedStore,storePreview=false}:{app:AppearanceApp;value:AppearancePreview;banner?:PreviewBanner;store?:StoreAppearance;storeId?:number;storeName?:string;published?:AppearancePreview;publishedStore?:StoreAppearance;storePreview?:boolean}){
 const [screen,setScreen]=useState(screens[app][0]?.value??'home');
 const [size,setSize]=useState<Size>('desktop');
 const [scheme,setScheme]=useState<'light'|'dark'>('light');
 const [ready,setReady]=useState(false);
 const [reset,setReset]=useState(0);
 const [baseline,setBaseline]=useState(false);
 const container=useRef<HTMLDivElement>(null);
 const frame=useRef<HTMLIFrameElement>(null);
 const origin=appOrigin(app);
 const {accent,font}=baseline&&published?published:value;
 const payload=useMemo(()=>parseAppearancePreview({accent,font,scheme,...(banner&&!baseline?{banner}:{}),...(store?{store:baseline&&publishedStore?publishedStore:store,storeName}:{})})??parseAppearancePreview({accent,font,scheme}),[accent,font,scheme,banner,store,storeName,baseline,publishedStore]);
 const latest=useRef(payload);latest.current=payload;
 const send=useCallback(()=>{if(origin&&latest.current)frame.current?.contentWindow?.postMessage({type:previewMessage,value:latest.current},origin)},[origin]);
 useEffect(()=>{
  const receive=(event:MessageEvent)=>{
   if(event.origin!==origin||event.source!==frame.current?.contentWindow||event.data?.type!==previewReady)return;
   setReady(true);send();
  };
  window.addEventListener('message',receive);return ()=>window.removeEventListener('message',receive);
 },[origin,send]);
 useEffect(()=>{if(ready&&payload)send()},[payload,ready,send]);
 const target=origin?new URL(app==='operator'?'/':screen,origin):null;
 if(target){
  target.searchParams.set('appearancePreview','1');
  if(storeId||storePreview)target.searchParams.set('previewStore',String(storeId??1));
  if(app==='operator')target.hash=screen;
 }
 const {width:deviceWidth,height}=sizes[size];
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Space wrap>
   {!storeId&&!storePreview?<Select aria-label="شاشة المعاينة" value={screen} options={screens[app]} style={{minWidth:150}}
    onChange={v=>{setReady(false);setScreen(v)}}/>:null}
   <Segmented aria-label="وضع المعاينة" value={scheme} onChange={v=>setScheme(v as 'light'|'dark')}
    options={[{label:'فاتح',value:'light'},{label:'داكن',value:'dark'}]}/>
   <Segmented aria-label="حجم العرض" value={size} onChange={v=>setSize(v as Size)}
    options={[{label:'كمبيوتر',value:'desktop'},{label:'تابلت',value:'tablet'},{label:'جوال',value:'mobile'}]}/>
  {(published||publishedStore)?<Segmented aria-label="المقارنة" value={baseline?'published':'draft'} onChange={v=>{setBaseline(v==='published');setReady(false);setReset(n=>n+1)}} options={[{label:'المسودة',value:'draft'},{label:'المنشور',value:'published'}]}/>:null}
   <Button onClick={()=>{setReady(false);setReset(n=>n+1)}}>إعادة التجربة</Button>
   <Button onClick={()=>{if(document.fullscreenElement)void document.exitFullscreen();else void container.current?.requestFullscreen()}}>توسيع المعاينة</Button>
  </Space>
  {!origin?<Alert type="warning" title="عنوان التطبيق للمعاينة غير مضبوط."/>:null}
  {origin&&!ready?<Typography.Text type="secondary">بانتظار اتصال التطبيق بالمعاينة.</Typography.Text>:null}
  <div ref={container} style={{width:'100%',overflow:'hidden',background:'var(--operator-border)',borderRadius:8}}>
   {target?<div style={{width:'100%',maxWidth:deviceWidth,height,margin:'0 auto',overflow:'hidden',direction:'ltr'}}>
    <iframe key={target.href+reset} ref={frame} name="appearance-preview" title="معاينة التطبيق" src={target.href}
     referrerPolicy="no-referrer" sandbox="allow-scripts allow-same-origin" onLoad={()=>send()}
     style={{width:'100%',height,border:0,display:'block'}}/>
   </div>:null}
  </div>
  <Typography.Text type="secondary">تجربة ببيانات اصطناعية. لا تنفذ الطلبات أو عمليات النشر.</Typography.Text>
 </Space>;
}
