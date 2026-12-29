export type SafetyCommand={kind:'order'|'resolution';target:number;requestId:string;reason:string;
 expectedVersion?:number;action?:'hold'|'release'};
export type InvalidSafetyEntry={key:string;raw:string;kind:'order'|'resolution'|null;target:number|null};
const prefix='bthwani.order-safety.v1.';
const scopeValid=(s:string)=>/^[a-f0-9]{64}$/.test(s);
const id=(n:unknown)=>typeof n==='number'&&Number.isSafeInteger(n)&&n>0;
export function validSafetyReason(s:string){
 return s===s.trim()&&[...s].length>=1&&[...s].length<=1000&&
  [...s].every(c=>{const n=c.codePointAt(0)??0;return n>=32&&(n<127||n>159)&&n!==65533});
}
function valid(v:unknown):v is SafetyCommand{
 if(!v||typeof v!=='object'||Array.isArray(v))return false;
 const c=v as SafetyCommand;
 return id(c.target)&&typeof c.requestId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(c.requestId)&&
  typeof c.reason==='string'&&validSafetyReason(c.reason)&&
  (c.kind==='resolution'?Object.keys(c).length===4:
   c.kind==='order'&&Object.keys(c).length===6&&typeof c.expectedVersion==='number'&&Number.isSafeInteger(c.expectedVersion)&&
   c.expectedVersion>=0&&c.expectedVersion<Number.MAX_SAFE_INTEGER&&(c.action==='hold'||c.action==='release'));
}
function base(scope:string){if(!scopeValid(scope))throw new Error('Invalid scope');return prefix+scope+'.'}
function key(scope:string,c:Pick<SafetyCommand,'kind'|'target'>){return base(scope)+c.kind+'.'+c.target}
export function inspectSafetyCommands(storage:Storage,scope:string){
 const start=base(scope),commands:SafetyCommand[]=[],invalid:InvalidSafetyEntry[]=[];
 for(let i=0;i<storage.length;i++){
  const k=storage.key(i);if(!k?.startsWith(start))continue;
  const raw=storage.getItem(k);if(raw===null)continue;
  let v:unknown;try{v=JSON.parse(raw)}catch{v=null}
  if(valid(v)&&key(scope,v)===k)commands.push(v);
  else{
   const match=/^(order|resolution)\.([1-9][0-9]*)$/.exec(k.slice(start.length));
   const target=Number(match?.[2]);invalid.push({key:k,raw,kind:match?.[1] as InvalidSafetyEntry['kind']??null,target:id(target)?target:null});
  }
 }
 return {commands,invalid};
}
export function saveSafetyCommand(storage:Storage,scope:string,c:SafetyCommand){
 if(!valid(c))throw new Error('Invalid command');
 const k=key(scope,c),raw=JSON.stringify(c),old=storage.getItem(k);
 if(old!==null&&old!==raw)throw new Error('Command pending');
 storage.setItem(k,raw);if(storage.getItem(k)!==raw)throw new Error('Command not saved');
}
export function removeSafetyCommand(storage:Storage,scope:string,c:SafetyCommand){
 if(!valid(c))throw new Error('Invalid command');
 const k=key(scope,c),raw=storage.getItem(k);
 if(raw===null)return;if(raw!==JSON.stringify(c))throw new Error('Command changed');
 storage.removeItem(k);if(storage.getItem(k)!==null)throw new Error('Command not removed');
}
export function archiveSafetyEntry(storage:Storage,scope:string,e:InvalidSafetyEntry){
 const found=inspectSafetyCommands(storage,scope).invalid.find(x=>x.key===e.key&&x.raw===e.raw);
 if(!found)throw new Error('Entry changed');
 const archive='bthwani.order-safety.archive.v1.'+scope+'.'+crypto.randomUUID();
 const raw=JSON.stringify({sourceKey:e.key,raw:e.raw});
 storage.setItem(archive,raw);
 if(storage.getItem(archive)!==raw||storage.getItem(e.key)!==e.raw)throw new Error('Archive failed');
 storage.removeItem(e.key);if(storage.getItem(e.key)!==null)throw new Error('Entry changed');
}
