import {useEffect,useRef,useState,type ComponentRef,type ReactNode} from 'react';
import { layout,spacing } from '@bthwani/design-system';
import { ScrollView,StatusBar,View,useWindowDimensions } from 'react-native';
import { useDesignTheme } from '../../theme/provider';
import { Banner,Button,ItemTitle,Row,Field,Body,Loading,Stack } from '../../components/primitives';
import type { Session } from '@bthwani/api-client';
import { PushDeviceRegistration, PushDeviceSettings } from '../push-devices/PushDevices';
import { ForegroundAlertMonitor, ForegroundAlertSettings } from '../foreground-alerts/ForegroundAlerts';
import {RecoveryEntry} from '../account-recovery/AccountRecovery';
import { PasswordPanel } from '../account-security';
import {CustomerDeviceActionSetting} from '../device-privacy/DeviceActionVerification';
import {DevicePrivacyGate,DevicePrivacyProvider,DevicePrivacySetting} from '../device-privacy/DevicePrivacy';
import { EnrollmentPanel } from '../enrollment/EnrollmentPanel';
import type { EnrollmentRole } from '../enrollment/account-enrollment';
import { useDeliveryBoard,type Client,type Send,type Commit } from './useDeliveryBoard';

export type { Client,Send,Commit } from './useDeliveryBoard';
type Props<T> = {
 enrollmentRole:Extract<EnrollmentRole,'customer'|'captain'>;
 title:string;
 subtitle:string;
 empty:string;
 onLogout?:()=>void;
 beforeLogout?:()=>Promise<void>;
 onBoardRead?:(items:T[],session:Session)=>void;
 showAccountSecurity?:boolean;
 showLogout?:boolean;
 workspaceHeader?:ReactNode|((client:Client,session:Session|undefined,scope:string|undefined)=>ReactNode);
 headerAction?:ReactNode;
 workspaceNotices?:(client:Client,session:Session)=>ReactNode;
 workspaceSidebar?:ReactNode;
 compactRefresh?:boolean;
 showRefresh?:boolean;
 workspaceFooter?:ReactNode;
 floatingFooter?:boolean;
 workspacePage?:boolean;
 workspaceFullscreen?:boolean;
 workspaceAccount?:boolean;
 authFooter?:ReactNode;
 load:(client:Client,session:Session)=>Promise<T[]|import('./board-polling').PartialBoardRead<T>>;
 renderWorkspace?:(api:Client,scope:string|undefined,busy:boolean,commit:Commit,rows:T[]|null,draftOwner:string|undefined,canEditDraft:boolean,session:Session|undefined,retryRead:()=>void)=>ReactNode;
 render:(items:T[],send:Send,busy:boolean,commit:Commit,reader:{client:Client;session:Session;scope:string|undefined;refresh:()=>void})=>ReactNode;
};

export function DeliveryBoard<T>({enrollmentRole:role,title,subtitle,empty,load,render,renderWorkspace,onLogout,beforeLogout,onBoardRead,showAccountSecurity,showLogout=false,workspaceHeader,headerAction,workspaceNotices,workspaceSidebar,compactRefresh=true,showRefresh=true,workspaceFooter,floatingFooter=false,workspacePage=false,workspaceFullscreen=false,workspaceAccount=false,authFooter}:Props<T>){
 const {client,session,verifiedScope,visible,email,setEmail,password,setPassword,rows,account,message,messageTone,readFailure,busy,logoutPending,
  act,enroll,commit,send,refreshNow,retryRead}=useDeliveryBoard(role,load,beforeLogout);
 const theme=useDesignTheme();
 const {width,height}=useWindowDimensions();
 const [footerHeight,setFooterHeight]=useState(0);
 const workspaceScroll=useRef<ComponentRef<typeof ScrollView>>(null);
 useEffect(()=>{if(workspaceFullscreen)workspaceScroll.current?.scrollTo({y:0,animated:false});},[workspaceFullscreen]);
 const floating=floatingFooter&&width<850&&height>=560;
 useEffect(()=>{
  if(visible&&session&&rows)onBoardRead?.(rows,session);
 },[visible,session,rows,onBoardRead]);
 const showWorkspaceChrome=!!session||!!renderWorkspace;
 const hasWorkspaceHeader=showWorkspaceChrome&&!!workspaceHeader;
 const workspaceHeaderContent=hasWorkspaceHeader?(typeof workspaceHeader==='function'?(client?workspaceHeader(client,logoutPending?undefined:session??undefined,logoutPending?undefined:verifiedScope):null):workspaceHeader):null;
 const board=<View style={{flex:1,flexDirection:showWorkspaceChrome&&workspaceSidebar?"row":"column"}}>{session&&client&&!logoutPending?<PushDeviceRegistration appRole={role} client={client} session={session}/>:null}{session&&client&&!logoutPending?<ForegroundAlertMonitor appRole={role} client={client} session={session}/>:null}{showWorkspaceChrome?workspaceSidebar:null}<View style={{flex:1,position:'relative'}}><ScrollView ref={workspaceScroll} testID={floating?'delivery-board-scroll-with-floating-footer':undefined} scrollEnabled={!workspaceFullscreen} style={{flex:1,backgroundColor:theme.canvas,marginBottom:floating?footerHeight+spacing.sm:undefined}} keyboardShouldPersistTaps="handled"
  contentContainerStyle={workspaceFullscreen?{flexGrow:1,padding:0}:{paddingHorizontal:spacing.lg,paddingTop:hasWorkspaceHeader?spacing.lg:spacing.md,paddingBottom:spacing.page}}>
  <Stack flex={workspaceFullscreen?1:undefined} width="100%" maxWidth={workspaceFullscreen?undefined:hasWorkspaceHeader?layout.workspace.maxContent:layout.mobile.maxContent} alignSelf="center" gap={workspaceFullscreen?"xs":"md"}>
   {hasWorkspaceHeader?(workspaceFullscreen?null:workspaceHeaderContent):<View style={{borderBottomWidth:1,borderBottomColor:theme.border,paddingBottom:spacing.sm}}>
    <Row alignItems="center" justifyContent="space-between" gap="sm">
     <Stack flex={1} gap="xs">
      <ItemTitle>{title}</ItemTitle>
      {!session&&subtitle?<Body size="caption" color="muted">{subtitle}</Body>:null}
     </Stack>
     {headerAction}
     {session&&!logoutPending&&showRefresh&&!workspaceFullscreen?<Button compact variant="ghost" disabled={busy} onPress={refreshNow}>تحديث الآن</Button>:null}
    </Row>
   </View>}
   {message ? (
    <Banner tone={messageTone === 'success' ? 'success' : 'warning'}>
     {message}
     {readFailure?<Button compact variant="secondary" disabled={busy} onPress={retryRead}>إعادة المحاولة الآن</Button>:null}
    </Banner>
   ) : null}
   {client&&session&&!logoutPending?workspaceNotices?.(client,session):null}
   {client&&!logoutPending?renderWorkspace?.(client,session&&rows?client.context(session):undefined,busy,commit,rows,session?client.context(session):undefined,!session||!!(rows&&client.context(session)),session&&rows?session:undefined,retryRead):null}
   {!client?<Body>تحقّق من إعدادات الاتصال بالخدمة.</Body>:hasWorkspaceHeader&&!workspacePage&&!workspaceAccount?null:!session?
    busy&&!email.trim()&&!password?<Body>جارٍ الدخول إلى حساب التطوير التجريبي...</Body>:<Stack background="surface" padding="lg" radius="card" gap="md">
     <Body emphasis="strong">الدخول إلى حسابك</Body>
     <Field label="البريد الإلكتروني" aria-label="البريد الإلكتروني" autoCapitalize="none"
      keyboardType="email-address" autoComplete="email" returnKeyType="next" value={email} onChangeText={setEmail} disabled={busy}/>
     <Field label="كلمة المرور" aria-label="كلمة المرور" secureTextEntry
      autoComplete="current-password" returnKeyType="done" onSubmitEditing={()=>{if(!busy&&email.trim()&&password)void act('login')}} value={password} onChangeText={setPassword} disabled={busy}/>
     <Button variant="primary" disabled={busy||!email.trim()||!password} onPress={()=>act('login')}>دخول</Button>
     <Button disabled={busy||!email.trim()||!password} onPress={()=>act('register')}>إنشاء حساب جديد</Button>
     <RecoveryEntry/>
     {authFooter}
    </Stack>:
    <>
     {!logoutPending&&(!workspaceHeader||workspacePage||workspaceAccount)?<Stack gap="md">
      {hasWorkspaceHeader&&showRefresh&&!workspaceFullscreen?<View style={compactRefresh?{alignItems:"flex-start"}:undefined}><Button compact={compactRefresh} variant={compactRefresh?"ghost":"secondary"} disabled={busy} onPress={refreshNow}>تحديث الآن</Button></View>:null}
      {!workspaceFullscreen?<EnrollmentPanel account={account} role={role} busy={busy} onEnroll={enroll}/>:null}
      {rows===null?(account===undefined&&(!message||busy)?<Loading/>:null):rows.length?render(rows,send,busy,commit,{client,session,scope:client.context(session),refresh:retryRead}):
       <Body background="surface" radius="medium" padding="lg">{empty}</Body>}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<PushDeviceSettings appRole={role} client={client} session={session}/>:null}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<ForegroundAlertSettings appRole={role}/>:null}
      {role==='customer'&&showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<CustomerDeviceActionSetting/>:null}
      {role==='captain'&&showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<DevicePrivacySetting/>:null}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<PasswordPanel key={`password:${client.context(session)}`} client={client} session={session}/>:null}
     </Stack>:null}
     {showLogout&&workspaceAccount?<Button variant="danger" disabled={busy} onPress={()=>{onLogout?.();void act('logout')}}>تسجيل الخروج</Button>:null}
    </>}
  </Stack>
 </ScrollView>{workspaceFullscreen&&workspaceHeaderContent?<View style={{position:'absolute',top:StatusBar.currentHeight??spacing.sm,start:spacing.sm,end:spacing.sm,zIndex:8}}>{workspaceHeaderContent}</View>:null}{floating?<View onLayout={event=>setFooterHeight(event.nativeEvent.layout.height)}
  style={{position:'absolute',bottom:spacing.sm,start:spacing.md,end:spacing.md}}>{workspaceFooter}</View>:workspaceFooter}</View></View>;
 return role==='captain'?<DevicePrivacyProvider appRole="captain" hasSession={!!session}>
  {visible?<DevicePrivacyGate onRecover={async()=>{onLogout?.();await act('logout');}}>{board}</DevicePrivacyGate>:null}
 </DevicePrivacyProvider>:visible?board:null;
}
