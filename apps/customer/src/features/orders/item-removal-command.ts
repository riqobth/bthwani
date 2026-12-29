export type ItemRemovalDecision = {
 requestId:string;expectedRevision:string;proposalId:string;accept:boolean;
};

export function validItemRemovalDecision(value:unknown):value is ItemRemovalDecision {
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const v=value as Partial<ItemRemovalDecision>;
 const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
 return Object.keys(v).length===4&&typeof v.requestId==='string'&&uuid.test(v.requestId)&&
  v.requestId!=='00000000-0000-0000-0000-000000000000'&&typeof v.proposalId==='string'&&uuid.test(v.proposalId)&&
  v.proposalId!=='00000000-0000-0000-0000-000000000000'&&typeof v.expectedRevision==='string'&&
  /^[1-9][0-9]*$/.test(v.expectedRevision)&&typeof v.accept==='boolean';
}
