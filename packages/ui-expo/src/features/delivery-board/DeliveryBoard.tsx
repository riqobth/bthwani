import type { ReactNode } from 'react';
import { layout,spacing } from '@bthwani/design-tokens';
import { ScrollView,View } from 'react-native';
import { useDesignTheme } from '../../theme/provider';
import { Button,Title,Field,Body,Loading,Stack } from '../../components';
import type { Session } from '@bthwani/api-client';
import { PushDeviceRegistration, PushDeviceSettings } from '../push-devices/PushDevices';
import { ForegroundAlertMonitor, ForegroundAlertSettings } from '../foreground-alerts/ForegroundAlerts';
import { PasswordPanel } from './PasswordPanel';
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
 showAccountSecurity?:boolean;
 workspaceHeader?:ReactNode;
 workspaceSidebar?:ReactNode;
 compactRefresh?:boolean;
 workspaceFooter?:ReactNode;
 workspacePage?:boolean;
 workspaceAccount?:boolean;
 load:(client:Client,session:Session)=>Promise<T[]|import('./board-polling').PartialBoardRead<T>>;
 market?:(api:Client,scope:string|undefined,busy:boolean,commit:Commit,rows:T[]|null,draftOwner:string|undefined,canEditDraft:boolean,session:Session|undefined)=>ReactNode;
 render:(items:T[],send:Send,busy:boolean,commit:Commit,reader:{client:Client;session:Session;scope:string|undefined})=>ReactNode;
};

export function DeliveryBoard<T>({enrollmentRole:role,title,subtitle,empty,load,render,market,onLogout,beforeLogout,showAccountSecurity,workspaceHeader,workspaceSidebar,compactRefresh=false,workspaceFooter,workspacePage=false,workspaceAccount=false}:Props<T>){
 const {client,session,visible,email,setEmail,password,setPassword,rows,account,message,messageTone,busy,logoutPending,
  act,enroll,commit,send,refreshNow}=useDeliveryBoard(role,load,beforeLogout);
 const theme=useDesignTheme();
 if(!visible)return null;
 return <View style={{flex:1,flexDirection:workspaceSidebar?"row":"column"}}>{session&&client&&!logoutPending?<PushDeviceRegistration appRole={role} client={client} session={session}/>:null}{session&&client&&!logoutPending?<ForegroundAlertMonitor appRole={role} client={client} session={session}/>:null}{workspaceSidebar}<View style={{flex:1}}><ScrollView style={{flex:1,backgroundColor:theme.canvas}} keyboardShouldPersistTaps="handled"
  contentContainerStyle={{paddingHorizontal:spacing.lg,paddingTop:workspaceHeader?spacing.lg:spacing.xxl,paddingBottom:spacing.page}}>
  <Stack width="100%" maxWidth={workspaceHeader?1440:layout.mobile.maxContent} alignSelf="center" gap="lg">
   {workspaceHeader??<Stack background="brand" radius="panel" padding="xl" gap="sm">
    <Body color="brandHighlight" emphasis="wordmark">BTHWANI</Body>
    <Title color="onBrand">{title}</Title>
    <Body color="onBrandMuted">{subtitle}</Body>
   </Stack>}
   {message ? (
    <Stack
     background={messageTone === 'success' ? 'successSurface' : 'warningSurface'}
     borderWidth={1}
     borderColor="border"
     radius="card"
     padding="md"
    >
     <Body
      role={messageTone === 'success' ? 'status' : 'alert'}
      color={messageTone === 'success' ? 'success' : 'warning'}
     >
      {message}
     </Body>
    </Stack>
   ) : null}
   {client&&!logoutPending?market?.(client,session&&rows?client.context(session):undefined,busy,commit,rows,session?client.context(session):undefined,!session||!!(rows&&client.context(session)),session&&rows?session:undefined):null}
   {!client?<Body>تحقّق من إعدادات الاتصال بالخدمة.</Body>:workspaceHeader&&!workspacePage&&!workspaceAccount?null:!session?
    <Stack background="surface" padding="lg" radius="card" gap="md">
     <Body emphasis="strong">الدخول إلى حسابك</Body>
     <Field label="البريد الإلكتروني" aria-label="البريد الإلكتروني" autoCapitalize="none"
      keyboardType="email-address" autoComplete="email" returnKeyType="next" value={email} onChangeText={setEmail} disabled={busy}/>
     <Field label="كلمة المرور" aria-label="كلمة المرور" secureTextEntry
      autoComplete="current-password" returnKeyType="done" onSubmitEditing={()=>{if(!busy&&email.trim()&&password)void act('login')}} value={password} onChangeText={setPassword} disabled={busy}/>
     <Button variant="primary" disabled={busy||!email.trim()||!password} onPress={()=>act('login')}>دخول</Button>
     <Button disabled={busy||!email.trim()||!password} onPress={()=>act('register')}>إنشاء حساب جديد</Button>
    </Stack>:
    <>
     {!logoutPending&&(!workspaceHeader||workspacePage||workspaceAccount)?<Stack gap="md">
      <View style={compactRefresh?{alignItems:"flex-start"}:undefined}><Button compact={compactRefresh} disabled={busy} onPress={refreshNow}>تحديث الآن</Button></View>
      <EnrollmentPanel account={account} role={role} busy={busy} onEnroll={enroll}/>
      {rows===null?(account===undefined&&(!message||busy)?<Loading/>:null):rows.length?render(rows,send,busy,commit,{client,session,scope:client.context(session)}):
       <Body background="surface" radius="medium" padding="lg">{empty}</Body>}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<PushDeviceSettings appRole={role} client={client} session={session}/>:null}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<ForegroundAlertSettings appRole={role}/>:null}
      {showAccountSecurity&&(!workspaceHeader||workspaceAccount)?<PasswordPanel key={client.context(session)} client={client} session={session}/>:null}
     </Stack>:null}
     {!workspaceHeader||workspaceAccount?<Button disabled={busy} onPress={()=>{onLogout?.();void act('logout')}}>تسجيل الخروج</Button>:null}
    </>}
  </Stack>
 </ScrollView>{workspaceFooter}</View></View>;
}
