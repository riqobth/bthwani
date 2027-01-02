import { controlMetrics,layout,spacing } from '@bthwani/design-system';
import { Alert,Badge,Button,Card,Grid,Layout,Space,Spin,Typography,theme,Drawer,AutoComplete,Tooltip } from 'antd';
import type { ComponentRef } from 'react';
import {useEffect,useRef,useState} from 'react';
import {useOperatorPwa} from '../features/pwa/useOperatorPwa';
import {useLocation,useNavigate} from 'react-router';
import {OperatorIcon} from '../ui/OperatorIcon';
import {operatorDestination,type OperatorSectionView} from '../ui/operator-destination';
import {matchesSearch} from '@bthwani/ui/shared/search-text';
import {parseIntegerInput,ServiceError,type OperatorMarketingCampaign,type OperatorOrderMonitorFilters} from '@bthwani/api-client';

import { OperatorAuth } from '../features/auth/OperatorAuth';
import {OperatorProfileMenu} from '../features/auth/OperatorProfileMenu';
import { OperatorPanels,sectionDescriptions } from '../features/dashboard/OperatorPanels';
import { useOperatorSession } from '../features/session/useOperatorSession';





import {navigationGroups,personalSections,operatorGroupFor} from '../ui/navigation-groups';
import {OperatorNavigation,useOperatorPins} from '../ui/OperatorNavigation';
import {OperatorHeadingWave} from '../ui/OperatorHeadingWave';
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
  const ledgerShoppingEvidenceId=firstSegment==='ledger'&&new URLSearchParams(location.search).get('view')==='shopping-evidence'
   ?parseIntegerInput(new URLSearchParams(location.search).get('evidenceId')??'',1,Number.MAX_SAFE_INTEGER):null;
  const captainTarget=firstSegment==='captains'?parseIntegerInput(new URLSearchParams(location.search).get('personId')??'',1,Number.MAX_SAFE_INTEGER):null;
  const {pins,toggle}=useOperatorPins();
  const [campaignMatches,setCampaignMatches]=useState<OperatorMarketingCampaign[]>([]);
  const [campaignRead,setCampaignRead]=useState<'idle'|'loading'|'ready'|'denied'|'error'>('idle');
  const [searchRevision,setSearchRevision]=useState(0);
  const [drawer,setDrawer]=useState(false);
  const [search,setSearch]=useState("");
  const searchInput=useRef<ComponentRef<typeof AutoComplete>>(null);
  const shortcut=typeof navigator!=='undefined'&&/Mac|iPhone|iPad/.test(navigator.platform)?'⌘ K':'Ctrl K';
  const {client,session,authState,submissions,openSupportCount,openSupportMore,supportCountReady,loadingQueue,queueReadState,bannerError,loggingOut,developerLoginPending,loadQueue,handleLogout,onUnauthorized,onForbidden}=useOperatorSession();
  const searching=search.trim().length>=2;
  useEffect(()=>{
   if(authState!=='ready')return;
   const focusSearch=(event:KeyboardEvent)=>{
    if(event.defaultPrevented||event.isComposing||event.altKey||event.shiftKey||
     !(event.ctrlKey||event.metaKey)||event.key.toLowerCase()!=='k')return;
    const modalOpen=Array.from(document.querySelectorAll<HTMLElement>('[role="dialog"][aria-modal="true"]'))
     .some(dialog=>{
      const {width,height}=dialog.getBoundingClientRect();
      return width>0&&height>0&&getComputedStyle(dialog).visibility!=='hidden';
     });
    if(modalOpen)return;
    event.preventDefault();
    searchInput.current?.focus();
   };
   window.addEventListener('keydown',focusSearch);
   return ()=>window.removeEventListener('keydown',focusSearch);
  },[authState]);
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
  if (authState === 'checking'||developerLoginPending) {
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

  const navigate=(key:string,targetId?:number,storeId?:number,orderStatus?:OperatorOrderMonitorFilters['status'],view?:OperatorSectionView)=>{
   void routerNavigate(operatorDestination(key,targetId,storeId,orderStatus,view));
   setDrawer(false);setSearch("");window.scrollTo({top:0});
  };
  const requestedView=new URLSearchParams(location.search).get('view');
  const navigation=<OperatorNavigation active={active} pins={pins} submissions={submissions.length}
   openSupportCount={openSupportCount} openSupportMore={openSupportMore} supportCountReady={supportCountReady} onNavigate={navigate}/>;
  const searchId=parseIntegerInput(search,1,Number.MAX_SAFE_INTEGER);
  const heading=links.find(([key])=>key===active)?.[1]??'الرئيسية';
  const headingContext=active==='overview'?'الرئيسية':
   navigationGroups.find(group=>group.key===operatorGroupFor(active))?.label;
  return (
    <Layout className="operator-shell" style={{minHeight:'100vh',background:token.colorBgLayout}}>
      {screens.lg?<Layout.Sider className="operator-sidebar" width={264} style={{position:'fixed',insetInlineStart:0,top:0,bottom:0}}>{navigation}</Layout.Sider>:null}
      <Layout className={'operator-main'+(screens.lg?' has-sidebar':'')} style={{minWidth:0}}>
       <Layout.Header className="operator-header" style={{borderBottom:`1px solid ${token.colorBorderSecondary}`}}>
        <div className="operator-header-start">
         {!screens.lg?<Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="فتح القائمة" icon={<OperatorIcon name="menu"/>} onClick={()=>setDrawer(true)}/>:null}
         <AutoComplete ref={searchInput} className="operator-global-search" value={search} onChange={setSearch}
          placeholder="بحث في اللوحة" aria-keyshortcuts="Control+K Meta+K"
          aria-label="البحث في الأقسام والمتاجر والحملات وحالات الدعم"
          prefix={<OperatorIcon name="search" size={18}/>}
          suffix={<span className="operator-search-shortcut" aria-hidden="true"><kbd>{shortcut}</kbd></span>}
          options={[
           ...(searchId!==null?[{value:"case:"+searchId,label:"فتح حالة الدعم #"+searchId}]:[]),
           ...(searchId!==null?[{value:"order:"+searchId,label:"فتح الطلب #"+searchId}]:[]),
           ...links.filter(([key,label])=>matchesSearch(search,[label,...(key==='merchants'?['إدارة التجار']:key==='stores'?['مراجعة المتاجر']:key==='content-reviews'?['مراجعات المتاجر']:[])])).map(([key,label])=>({value:'section:'+key,label})),
           ...campaignMatches.filter(c=>matchesSearch(search,[c.title,c.storeName,c.id])).slice(0,8)
            .map(c=>({value:'campaign:'+c.id,label:c.title+' · '+c.storeName})),
           ...submissions.filter(s=>matchesSearch(search,[s.name,s.city,s.id])).slice(0,8)
            .map(s=>({value:'store:'+s.id,label:s.name+' · '+s.city+' · #'+s.id})),
          ]}
          onSelect={value=>{
           if(value.startsWith('case:'))navigate('support',Number(value.slice(5)));
           else if(value.startsWith('order:'))navigate('order-monitor',Number(value.slice(6)));
           else if(value.startsWith('section:'))navigate(value.slice(8));
           else if(value.startsWith('campaign:'))navigate('marketing-campaigns',Number(value.slice(9)));
           else {const store=submissions.find(s=>'store:'+s.id===value);if(store)navigate('stores',store.id)}
          }}/>
         {searching&&(campaignRead==='loading'||queueReadState==='loading')?<Typography.Text role="status" type="secondary">جارٍ تحميل نتائج البحث…</Typography.Text>:null}
         {searching&&(campaignRead==='denied'||queueReadState==='denied')?<Typography.Text role="status" type="warning">بعض نتائج البحث غير متاحة لهذا الحساب.</Typography.Text>:null}
         {searching&&(campaignRead==='error'||queueReadState==='error')?<Space role="status" size="small">
          <Typography.Text type="warning">تعذر تحميل بعض نتائج البحث.</Typography.Text>
          <Button size="small" onClick={()=>{if(campaignRead==='error')setSearchRevision(n=>n+1);if(queueReadState==='error')void loadQueue()}}>إعادة المحاولة</Button>
         </Space>:null}
        </div>
        <Space className="operator-header-actions" wrap>
         {pwaInstall}
         <Tooltip title={supportCountReady?'حالات الدعم المفتوحة':'عدد حالات الدعم غير متاح'}><Badge count={supportCountReady?(openSupportMore?openSupportCount+'+':openSupportCount):'—'} overflowCount={99} size="small"><Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="حالات الدعم" icon={<OperatorIcon name="bell"/>} onClick={()=>navigate('support')}/></Badge></Tooltip>
         <OperatorProfileMenu client={client} session={session} loggingOut={loggingOut}
          onSecurity={()=>navigate('security')} onLogout={()=>void handleLogout()} onUnauthorized={onUnauthorized}/>
        </Space>
       </Layout.Header>
       <Layout.Content className="operator-workspace">
        <div style={{display:"flex",flexDirection:"column",gap:spacing.lg,minWidth:0}}>
         <header className="operator-page-heading">
          <OperatorHeadingWave/>
          {headingContext?<span className="operator-page-context">{headingContext}</span>:null}
          <Space align="center" wrap>
           <Typography.Title level={1} style={{margin:0}}>{active==='overview'?'مرحبًا بك في بثواني':heading}</Typography.Title>
           {active!=='security'?<Tooltip title={pins.includes(active)?'إزالة من المثبتة':'تثبيت القسم'}>
            <Button aria-label={pins.includes(active)?'إزالة القسم من المثبتة':'تثبيت القسم'} aria-pressed={pins.includes(active)}
             icon={<OperatorIcon name="pin"/>} onClick={()=>toggle(active)}/>
           </Tooltip>:null}
          </Space>
          <Typography.Text type="secondary">{sectionDescriptions[active]}</Typography.Text>
         </header>
         {bannerError?<Alert type="error" showIcon title={bannerError}/>:null}
         <OperatorPanels client={client} session={session} submissions={submissions} loadingQueue={loadingQueue} queueFailed={queueReadState==='error'}
          activeKey={active} sectionView={requestedView} sectionNavigationKey={location.key} storeReviewTarget={storeReviewTarget} storeReviewNavigationKey={location.key} ledgerOrderId={ledgerOrderId??undefined} ledgerStoreId={ledgerStoreId??undefined} ledgerShoppingEvidenceId={ledgerShoppingEvidenceId??undefined} captainTarget={captainTarget??undefined} supportTarget={supportTarget} onNavigate={navigate} onReload={loadQueue} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
        </div>
       </Layout.Content>
      </Layout>
      <Drawer title="القائمة" size="min(340px, 90vw)" placement="right" open={drawer} onClose={()=>setDrawer(false)} styles={{body:{padding:0}}}>{navigation}</Drawer>
    </Layout>
  );
}
