import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {record,isTimestamp} from '../../validation/primitives';

export type SystemWindow = 1 | 5 | 15 | 1440;
export type SystemReport = components['schemas']['OperatorSystemReport'];
export type SystemRow = components['schemas']['OperatorSystemRow'];
export type SystemTrace = components['schemas']['OperatorSystemTraceSample'];
export type SystemInterval = components['schemas']['OperatorSystemInterval'];
export type SystemRoute = components['schemas']['OperatorSystemRouteSummary'];

const count = (v:unknown):v is number => typeof v==='number' && Number.isSafeInteger(v) && v>=0;
const nullableCount = (v:unknown) => v===null || count(v);
const duration = (v:unknown) => typeof v==='number' && Number.isFinite(v) && v>=0;
const nullableDuration = (v:unknown) => v===null || duration(v);
const validInterval = (v:unknown):v is SystemInterval => record(v) &&
 isTimestamp(v.from) && isTimestamp(v.to) && Date.parse(v.to)>Date.parse(v.from) &&
 typeof v.partial==='boolean' && count(v.requests) && count(v.errors) && v.errors<=v.requests &&
 nullableDuration(v.p95Millis) && count(v.queries) && count(v.jobQueries) && v.jobQueries<=v.queries &&
 count(v.queryErrors) && v.queryErrors<=v.queries && nullableDuration(v.queryP95Millis) &&
 count(v.jobs) && count(v.jobErrors) && v.jobErrors<=v.jobs && nullableDuration(v.jobP95Millis) &&
 count(v.dependencies) && count(v.dependencyErrors) && v.dependencyErrors<=v.dependencies && nullableDuration(v.dependencyP95Millis) &&
 typeof v.webhookQueueAvailable==='boolean' && nullableDuration(v.webhookOldestDueSeconds) &&
 (v.webhookQueueAvailable || v.webhookOldestDueSeconds===null);
const validRoute = (v:unknown):v is SystemRoute => record(v) &&
 typeof v.method==='string' && v.method.length<=20 && typeof v.route==='string' && v.route.length<=300 &&
 count(v.count) && count(v.errors) && v.errors<=v.count && nullableDuration(v.p95Millis);
const validTrace = (v:unknown):v is SystemTrace => record(v) && isTimestamp(v.at) &&
 typeof v.route==='string' && v.route.length<=300 && typeof v.method==='string' &&
 count(v.status) && duration(v.millis) && count(v.queries) && duration(v.queryMillis) && count(v.queryErrors);
const dependencies = ['identity','payments','webhook'];
const jobNames = ['offer_alerts','store_marketing','order_attention','provider_reconciliation','webhook_delivery'];
const families = ['commerce','finance','catalog','transport','identity','other'];
const waits = ['Lock','IO','LWLock','Client','Timeout','Other'];
const validRow = (v:unknown):v is SystemRow => record(v) &&
 Object.keys(v).length===7 && typeof v.route==='string' && v.route.length<=300 &&
 typeof v.method==='string' && typeof v.outcome==='string' && typeof v.job==='string' &&
 count(v.status) && count(v.count) &&
 (v.p95Millis===null || (typeof v.p95Millis==='number' && Number.isFinite(v.p95Millis) && v.p95Millis>=0));

export function systemObservabilityOperations({api,headers,bounded}:ClientContext) {
 return {
  operatorSystemReport:(session:Session,minutes:SystemWindow)=>bounded(async signal=>{
   if (![1,5,15,1440].includes(minutes)) throw new ServiceError(400);
   const r=await api.GET('/operator/system/observability',{signal,headers:headers(session),params:{query:{minutes}}});
   if(!r.response.ok) throw new ServiceError(r.response.status);
   const p=r.data as unknown;
   if(!record(p) || !isTimestamp(p.from) || !isTimestamp(p.to) ||
    typeof p.partial!=='boolean' || typeof p.stale!=='boolean' || typeof p.truncated!=='boolean' ||
    !count(p.requests) || !count(p.errors) || p.errors>p.requests ||
    !count(p.clientErrors) || p.clientErrors+p.errors>p.requests || !nullableDuration(p.p95Millis) ||
    !Array.isArray(p.timeline) || p.timeline.length>160 || !p.timeline.every(validInterval) ||
    !Array.isArray(p.routes) || p.routes.length>20 || !p.routes.every(validRoute) ||
    !count(p.traceDropped) || !duration(p.traceSampleRate) || (p.traceSampleRate as number)>1 ||
    !Array.isArray(p.traces) || p.traces.length>100 || !p.traces.every(validTrace) ||
    !['available','partial','unavailable'].includes(String(p.postgresState)) ||
    !(p.webhookQueue===null || (record(p.webhookQueue) && nullableDuration(p.webhookQueue.oldestDueSeconds))) ||
    !Array.isArray(p.statements) || p.statements.length>6 ||
    !p.statements.every(x=>record(x)&&families.includes(String(x.family))&&count(x.calls)&&duration(x.millis)) ||
    !Array.isArray(p.databaseWaits) || p.databaseWaits.length>6 ||
    !p.databaseWaits.every(x=>record(x)&&waits.includes(String(x.category))&&count(x.connections)) ||
    !nullableCount(p.poolWaitCount) || !nullableCount(p.poolCancelled) ||
    !(p.poolWaitMillis===null || (typeof p.poolWaitMillis==='number' && Number.isFinite(p.poolWaitMillis) && p.poolWaitMillis>=0)) ||
    !Array.isArray(p.http) || p.http.length>100 || !p.http.every(validRow) ||
    !Array.isArray(p.queries) || p.queries.length>100 || !p.queries.every(validRow) ||
    !Array.isArray(p.dependencies) || p.dependencies.length>12 ||
    !p.dependencies.every(x=>record(x)&&dependencies.includes(String(x.name))&&
      ['success','error','timeout','cancelled'].includes(String(x.outcome))&&count(x.count)&&nullableDuration(x.p95Millis)) ||
    !Array.isArray(p.jobs) || p.jobs.length>20 || !p.jobs.every(x=>validRow(x) && jobNames.includes(x.job) &&
      ['success','error','timeout','cancelled'].includes(x.outcome)) ||
    !record(p.pool) || !Object.entries(p.pool).every(([k,v])=>['used','idle','constructing','limit'].includes(k)&&count(v)))
    throw new ServiceError(503);
   return p as SystemReport;
  })
 };
}
