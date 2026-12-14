import { ServiceError, type AccountProfile, type Session, type productClient } from '../../api-client/src';

type Client = Pick<ReturnType<typeof productClient>,'context'|'me'|'registerPerson'|'applyMerchant'|'applyCaptain'>;
export type EnrollmentRole='customer'|'merchant'|'captain';
export type EnrollmentAction='register'|'apply';
export type AccountState=AccountProfile|null|undefined;

export async function readAccount(api:Client,session:Session):Promise<AccountProfile|null>{
 try{
  const profile=await api.me(session);
  if(!api.context(session))throw new ServiceError(503);
  return profile;
 }catch(e){
  if(e instanceof ServiceError&&e.status===404&&api.context(session))return null;
  throw e;
 }
}
export function enrollmentAction(profile:AccountState,role:EnrollmentRole):EnrollmentAction|null{
 if(profile===undefined)return null;
 if(profile===null)return 'register';
 if(role==='merchant'&&profile.merchantState==='none')return 'apply';
 if(role==='captain'&&profile.captainState==='none')return 'apply';
 return null;
}
export async function performEnrollment(api:Client,session:Session,role:EnrollmentRole,action:EnrollmentAction):Promise<AccountProfile|null>{
 // Re-read authoritative state before an explicit command; never turn a
 // stale registration click into a role application or a second operation.
 const before=await readAccount(api,session);
 if(enrollmentAction(before,role)!==action)return before;
 const saved=action==='register'?await api.registerPerson(session):
  role==='merchant'?await api.applyMerchant(session):await api.applyCaptain(session);
 const current=await readAccount(api,session);
 if(!current||current.personId!==saved.personId||(before&&before.personId!==current.personId))throw new ServiceError(503);
 return current;
}
