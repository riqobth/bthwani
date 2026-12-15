import { Button, Body, Stack } from '../../components';
import { enrollmentAction,type AccountState,type EnrollmentAction,type EnrollmentRole } from './account-enrollment';

export function EnrollmentPanel({account,role,busy,onEnroll}:{account:AccountState;role:EnrollmentRole;busy:boolean;onEnroll:(action:EnrollmentAction)=>void}){
 if(account===undefined)return null;
 const action=enrollmentAction(account,role);
 const state=account===null?'none':role==='merchant'?account.merchantState:role==='captain'?account.captainState:'active';
 if(account&&state==='active')return null;
 const message=account===null?'أكمل إنشاء حساب بثواني المرتبط بجلسة الدخول الحالية.':
  state==='pending'?'طلب الانضمام قيد المراجعة. لا تتاح صلاحيات الدور قبل القبول.':
  state==='suspended'||state==='inactive'?'الدور غير نشط. تواصل مع المشغل لمراجعة حالته.':
  role==='merchant'?'يمكنك إرسال طلب الانضمام كتاجر.':
  'يمكنك إرسال طلب الانضمام ككابتن.';
 return <Stack gap="md" padding="lg" borderWidth={1} borderColor="border" radius="medium">
  <Body align="right">{message}</Body>
  {action?<Button disabled={busy} onPress={()=>onEnroll(action)}>{action==='register'?'إكمال إنشاء الحساب':role==='merchant'?'إرسال طلب الانضمام كتاجر':'إرسال طلب الانضمام ككابتن'}</Button>:null}
 </Stack>;
}
