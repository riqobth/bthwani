import { controlMetrics,layout,spacing } from '@bthwani/design-tokens';
import { Alert,Badge,Button,Card,Grid,Layout,Space,Spin,Typography,theme,Drawer,AutoComplete,Input,Tooltip } from 'antd';
import {useEffect,useState} from 'react';
import {useOperatorPwa} from '../features/pwa/useOperatorPwa';
import {useLocation,useNavigate} from 'react-router';
import {OperatorIcon} from '../ui/OperatorIcon';
import {matchesOperatorSearch} from '../ui/navigation-search';
import {parseIntegerInput,ServiceError,type OperatorMarketingCampaign,type OperatorOrderMonitorFilters} from '@bthwani/api-client';
import {themes} from '@bthwani/design-tokens';
import { OperatorAuth } from '../features/auth/OperatorAuth';
import {OperatorProfileMenu} from '../features/auth/OperatorProfileMenu';
import { OperatorPanels,sectionDescriptions } from '../features/dashboard/OperatorPanels';
import { useOperatorSession } from '../features/session/useOperatorSession';



const operatorBrand=themes.light.brand;

import {navigationGroups,personalSections} from '../ui/navigation-groups';
import {OperatorNavigation,useOperatorPins} from '../ui/OperatorNavigation';
const links=[...navigationGroups.flatMap(group=>group.items),...personalSections];
const validSections=new Set<string>(links.map(([key])=>key));

export function App() {
  const pwaInstall=useOperatorPwa();
  const {token}=theme.useToken();
  const screens=Grid.useBreakpoint();
  const location=useLocation();
  const routerNavigate=useNavigate();
  const routeParts=location.pathname.split('/').filter(Boolean);
  const firstSegment=routeParts[0];
  const active=firstSegment==='support'?'support':firstSegment==='stores'?'stores':firstSegment&&validSections.has(firstSegment)?firstSegment:'overview';
  const supportCaseId=firstSegment==='support'&&routeParts[1]?parseIntegerInput(routeParts[1],1,Number.MAX_SAFE_INTEGER):null;
  const supportTarget=supportCaseId!==null?supportCaseId:undefined;
  const storeRouteId=firstSegment==='stores'&&routeParts[1]?parseIntegerInput(routeParts[1],1,Number.MAX_SAFE_INTEGER):null;
  const storeReviewTarget=storeRouteId!==null?storeRouteId:undefined;
  const ledgerOrderId=firstSegment==='ledger'?parseIntegerInput(new URLSearchParams(location.search).get('orderId')??'',1,Number.MAX_SAFE_INTEGER):null;
  const ledgerStoreId=firstSegment==='ledger'?parseIntegerInput(new URLSearchParams(location.search).get('storeId')??'',1,Number.MAX_SAFE_INTEGER):null;
  const captainTarget=firstSegment==='captains'?parseIntegerInput(new URLSearchParams(location.search).get('personId')??'',1,Number.MAX_SAFE_INTEGER):null;
  const {pins,toggle}=useOperatorPins();
  const [campaignMatches,setCampaignMatches]=useState<OperatorMarketingCampaign[]>([]);
  const [campaignRead,setCampaignRead]=useState<'idle'|'loading'|'ready'|'denied'|'error'>('idle');
  const [searchRevision,setSearchRevision]=useState(0);
  const [drawer,setDrawer]=useState(false);
  const [search,setSearch]=useState("");
  const {client,session,authState,submissions,openSupportCount,openSupportMore,supportCountReady,loadingQueue,queueReadState,bannerError,loggingOut,loadQueue,handleLogout,onUnauthorized,onForbidden}=useOperatorSession();
  const searching=search.trim().length>=2;
  // biome-ignore lint/correctness/useExhaustiveDependencies: searchRevision retries the authorized read.
  useEffect(()=>{
   let live=true;
   setCampaignMatches([]);
   if(authState!=='ready'||!searching){setCampaignRead('idle');return}
   setCampaignRead('loading');
   void client.operatorCampaigns(session).then(rows=>{
    if(live){setCampaignMatches(rows);setCampaignRead('ready')}
   },err=>{
    if(!live)return;
    if(err instanceof ServiceError&&err.status===401){setCampaignRead('denied');onUnauthorized();return}
    if(err instanceof ServiceError&&err.status===403){setCampaignRead('denied');return}
    setCampaignRead('error');
   });
   return ()=>{live=false};
  },[authState,client,session,searching,searchRevision,onUnauthorized]);
  if (authState === 'checking') {
    return (
      <div style={{ minHeight: '100vh', display: 'grid', placeItems: 'center' }}>
        <Spin size="large" />
      </div>
    );
  }

  if (authState === 'unauthenticated') {
    return <OperatorAuth client={client} onAuthenticated={loadQueue} />;
  }

  if (authState === 'forbidden') {
    return (
      <div style={{ maxWidth: layout.workspace.authWidth, margin: spacing.page+'px auto', padding: spacing.lg }}>
        <Card>
          <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
            <Alert
              type="error"
              showIcon
              title="الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف."
            />
            {bannerError ? <Alert type="warning" showIcon title={bannerError} /> : null}
            <Button onClick={() => void handleLogout()} loading={loggingOut}>
              تسجيل الخروج
            </Button>
          </Space>
        </Card>
      </div>
    );
  }

  if (authState === 'error') {
    return (
      <div style={{ maxWidth: layout.workspace.authWidth, margin: spacing.page+'px auto', padding: spacing.lg }}>
        <Card>
          <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
            <Alert type="error" showIcon title={bannerError ?? 'تعذر الاتصال بالخدمة.'} />
            <Button type="primary" onClick={() => void loadQueue()}>
              إعادة المحاولة
            </Button>
          </Space>
        </Card>
      </div>
    );
  }

  const navigate=(key:string,targetId?:number,storeId?:number,orderStatus?:OperatorOrderMonitorFilters['status'])=>{
   const storeOrders=key==='order-monitor'&&storeId!==undefined
    ?new URLSearchParams({storeId:String(storeId),...(orderStatus?{status:orderStatus}:{})}):null;
   void routerNavigate(storeOrders?`/order-monitor?${storeOrders}`:key==='marketing-campaigns'&&targetId!==undefined?`/marketing-campaigns?campaign=${targetId}`:key==='captains'&&targetId!==undefined?`/captains?personId=${targetId}`:(key==='dispatch-monitor'||key==='order-monitor')&&targetId!==undefined?`/${key}?orderId=${targetId}&open=1`:key==='ledger'&&storeId!==undefined?`/ledger?storeId=${storeId}`:key==='ledger'&&targetId!==undefined?`/ledger?orderId=${targetId}`:key==='appearance-merchant'?'/appearance/merchant':(key==='support'||key==='stores')&&targetId!==undefined?`/${key}/${targetId}`:`/${key}`);
   setDrawer(false);setSearch("");window.scrollTo({top:0});
  };
  const navigation=<OperatorNavigation active={active} pins={pins} submissions={submissions.length}
   openSupportCount={openSupportCount} openSupportMore={openSupportMore} supportCountReady={supportCountReady} onNavigate={navigate}/>;
  const searchId=parseIntegerInput(search,1,Number.MAX_SAFE_INTEGER);
  const heading=links.find(([key])=>key===active)?.[1]??'الرئيسية';
  return (
    <Layout style={{minHeight:'100vh',background:token.colorBgLayout}}>
      {screens.lg?<Layout.Sider width={240} style={{position:'fixed',right:0,top:0,bottom:0,overflow:'auto',background:'var(--operator-brand, '+operatorBrand+')'}}>{navigation}</Layout.Sider>:null}
      <Layout style={{marginRight:screens.lg?240:0,minWidth:0}}>
       <Layout.Header style={{background:token.colorBgContainer,borderBottom:`1px solid ${token.colorBorderSecondary}`,
        height:'auto',lineHeight:'normal',padding:spacing.lg,display:'flex',alignItems:'center',
        justifyContent:'space-between',gap:spacing.md,flexWrap:'wrap'}}>
        <div className="operator-header-start">
         {!screens.lg?<Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="فتح القائمة" icon={<OperatorIcon name="menu"/>} onClick={()=>setDrawer(true)}/>:null}
         <AutoComplete className="operator-global-search" value={search} onChange={setSearch}
          options={[
           ...(searchId!==null?[{value:"case:"+searchId,label:"فتح حالة الدعم #"+searchId}]:[]),
           ...(searchId!==null?[{value:"order:"+searchId,label:"فتح الطلب #"+searchId}]:[]),
           ...links.filter(([key,label])=>matchesOperatorSearch(search,[label,...(key==='merchants'?['إدارة التجار']:key==='stores'?['مراجعة المتاجر']:key==='content-reviews'?['مراجعات المتاجر']:[])])).map(([key,label])=>({value:'section:'+key,label})),
           ...campaignMatches.filter(c=>matchesOperatorSearch(search,[c.title,c.storeName,c.id])).slice(0,8)
            .map(c=>({value:'campaign:'+c.id,label:c.title+' · '+c.storeName})),
           ...submissions.filter(s=>matchesOperatorSearch(search,[s.name,s.city,s.id])).slice(0,8)
            .map(s=>({value:'store:'+s.id,label:s.name+' · '+s.city+' · #'+s.id})),
          ]}
          onSelect={value=>{
           if(value.startsWith('case:'))navigate('support',Number(value.slice(5)));
           else if(value.startsWith('order:'))navigate('order-monitor',Number(value.slice(6)));
           else if(value.startsWith('section:'))navigate(value.slice(8));
           else if(value.startsWith('campaign:'))navigate('marketing-campaigns',Number(value.slice(9)));
           else {const store=submissions.find(s=>'store:'+s.id===value);if(store)navigate('stores',store.id)}
          }}>
          <Input prefix={<OperatorIcon name="search" size={18}/>} placeholder="ابحث في الأقسام والمتاجر والحملات" aria-label="البحث في الأقسام والمتاجر والحملات وحالات الدعم"/>
         </AutoComplete>
         {searching&&(campaignRead==='loading'||queueReadState==='loading')?<Typography.Text role="status" type="secondary">جارٍ تحميل نتائج البحث…</Typography.Text>:null}
         {searching&&(campaignRead==='denied'||queueReadState==='denied')?<Typography.Text role="status" type="warning">بعض نتائج البحث غير متاحة لهذا الحساب.</Typography.Text>:null}
         {searching&&(campaignRead==='error'||queueReadState==='error')?<Space role="status" size="small">
          <Typography.Text type="warning">تعذر تحميل بعض نتائج البحث.</Typography.Text>
          <Button size="small" onClick={()=>{if(campaignRead==='error')setSearchRevision(n=>n+1);if(queueReadState==='error')void loadQueue()}}>إعادة المحاولة</Button>
         </Space>:null}
        </div>
        <Space wrap>
         {pwaInstall}
         <Tooltip title={supportCountReady?'حالات الدعم المفتوحة':'عدد حالات الدعم غير متاح'}><Badge count={supportCountReady?(openSupportMore?openSupportCount+'+':openSupportCount):'—'} overflowCount={99} size="small"><Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="حالات الدعم" icon={<OperatorIcon name="bell"/>} onClick={()=>navigate('support')}/></Badge></Tooltip>
         <OperatorProfileMenu client={client} session={session} loggingOut={loggingOut}
          onSecurity={()=>navigate('security')} onLogout={()=>void handleLogout()} onUnauthorized={onUnauthorized}/>
        </Space>
       </Layout.Header>
       <Layout.Content style={{padding:screens.md?spacing.xxl:spacing.lg,width:'100%',maxWidth:1600,marginInline:'auto'}}>
        <div style={{display:"flex",flexDirection:"column",gap:spacing.lg,minWidth:0}}>
         <div className="operator-page-heading">
          <span className="operator-page-context">مساحة المشغل</span>
          <Space align="center" wrap>
           <Typography.Title level={2} style={{margin:0}}>{heading}</Typography.Title>
           {active!=='security'?<Tooltip title={pins.includes(active)?'إزالة من المثبتة':'تثبيت القسم'}>
            <Button aria-label={pins.includes(active)?'إزالة القسم من المثبتة':'تثبيت القسم'} aria-pressed={pins.includes(active)}
             icon={<OperatorIcon name="pin"/>} onClick={()=>toggle(active)}/>
           </Tooltip>:null}
          </Space>
          <Typography.Text type="secondary">{sectionDescriptions[active]}</Typography.Text>
         </div>
         {bannerError?<Alert type="error" showIcon title={bannerError}/>:null}
         <OperatorPanels client={client} session={session} submissions={submissions} loadingQueue={loadingQueue} queueFailed={queueReadState==='error'}
          activeKey={active} storeReviewTarget={storeReviewTarget} storeReviewNavigationKey={location.key} ledgerOrderId={ledgerOrderId??undefined} ledgerStoreId={ledgerStoreId??undefined} captainTarget={captainTarget??undefined} supportTarget={supportTarget} onNavigate={navigate} onReload={loadQueue} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
        </div>
       </Layout.Content>
      </Layout>
      <Drawer title="القائمة" placement="right" open={drawer} onClose={()=>setDrawer(false)} styles={{body:{padding:0}}}>{navigation}</Drawer>
    </Layout>
  );
}
