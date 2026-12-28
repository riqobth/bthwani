export type SharedListLine={storeId:number;itemId:number;quantity:number};
const validId=(n:number)=>Number.isSafeInteger(n)&&n>0;

// Links carry public offer references and quantities only.
export function encodeSharedList(lines:readonly SharedListLine[]):string|null{
 if(!lines.length||lines.length>50)return null;
 const keys=new Set<string>(),stores=new Set<number>();
 for(const line of lines){
  if(!validId(line.storeId)||!validId(line.itemId)||!validId(line.quantity)||line.quantity>10000)return null;
  const key=`${line.storeId}.${line.itemId}`;
  if(keys.has(key))return null;
  keys.add(key);stores.add(line.storeId);
 }
 if(stores.size>10)return null;
 const encoded=`1~${lines.map(x=>[x.storeId,x.itemId,x.quantity].join('.')).join('~')}`;
 return encoded.length<=2000?encoded:null;
}
export function decodeSharedList(value:string):SharedListLine[]|null{
 if(value.length>2000||!value.startsWith('1~'))return null;
 const lines:SharedListLine[]=[];
 for(const part of value.slice(2).split('~')){
  if(!/^[1-9][0-9]{0,15}\.[1-9][0-9]{0,15}\.[1-9][0-9]{0,4}$/.test(part))return null;
  const [storeId,itemId,quantity]=part.split('.').map(Number);
  if(storeId===undefined||itemId===undefined||quantity===undefined)return null;
  lines.push({storeId,itemId,quantity});
 }
 return encodeSharedList(lines)===value?lines:null;
}
