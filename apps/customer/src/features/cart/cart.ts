import { parseIntegerInput,type Offer,type ReviewedCheckout } from '@bthwani/api-client';

type Expected=ReviewedCheckout['items'][number]['expected'];
export type DraftLine={itemId:number;raw:string;expected:Expected};
export type Cart=Record<number,DraftLine>;
export type StoreCarts=Record<number,Cart>;
export type CartDrafts={owner:string|undefined;stores:StoreCarts};
// A transient unavailable read hides the draft but does not change its owner.
// An actual identity change discards the old draft; it is never reassigned.
export function adoptDraftOwner(drafts:CartDrafts,owner:string|undefined):CartDrafts{
 return drafts.owner===owner?drafts:{owner,stores:{}};
}
export function visibleDrafts(drafts:CartDrafts,owner:string|undefined,ready:boolean):StoreCarts{
 return ready&&drafts.owner===owner?drafts.stores:{};
}
export function updateDraft(drafts:CartDrafts,owner:string|undefined,id:number,update:(cart:Cart)=>Cart):CartDrafts{
 if(drafts.owner!==owner)return drafts;
 return {owner,stores:{...drafts.stores,[id]:update(drafts.stores[id]??{})}};
}

const expectedOffer=(offer:Offer):Expected=>({title:offer.title,unit:offer.unit,priceMinor:offer.priceMinor,currency:offer.currency,
 ...(offer.catalogIdentityVersion?{catalogIdentityVersion:offer.catalogIdentityVersion}:{})});
export function draftQuantity(line:DraftLine){return parseIntegerInput(line.raw,0,10000)}
export function sameOffer(line:DraftLine,offer:Offer){
 const e=line.expected;
 return e.title===offer.title&&e.unit===offer.unit&&e.priceMinor===offer.priceMinor&&e.currency===offer.currency&&
  (e.catalogIdentityVersion===undefined||e.catalogIdentityVersion===offer.catalogIdentityVersion);
}
export function editLine(cart:Cart,offer:Offer,raw:string):Cart{
 const previous=cart[offer.id];
 if(draftQuantity({itemId:offer.id,raw,expected:expectedOffer(offer)})===0){
  return removeLine(cart,offer.id);
 }
 return {...cart,[offer.id]:{itemId:offer.id,raw,expected:previous?.expected??expectedOffer(offer)}};
}
export function removeLine(cart:Cart,id:number):Cart{
 const next={...cart};delete next[id];return next;
}
// A recovered attempt can outlive edits to the current cart. Retire only the
// exact reviewed basket; a changed basket belongs to the customer’s next review.
export function retireReviewedCart(cart:Cart,items:ReviewedCheckout['items']):Cart{
 const lines=Object.values(cart);
 if(lines.length!==items.length||!lines.every(line=>{
  const item=items.find(entry=>entry.itemId===line.itemId);
  return item&&draftQuantity(line)===item.quantity&&line.expected.title===item.expected.title&&
   line.expected.unit===item.expected.unit&&line.expected.priceMinor===item.expected.priceMinor&&
   line.expected.currency===item.expected.currency&&(line.expected.catalogIdentityVersion===undefined||line.expected.catalogIdentityVersion===item.expected.catalogIdentityVersion);
 }))return cart;
 return {};
}
export function reviewLine(cart:Cart,offer:Offer):Cart{
 const line=cart[offer.id];
 return line?{...cart,[offer.id]:{...line,expected:expectedOffer(offer)}}:cart;
}

// Apply a discovery card action to the current draft without changing the
// reviewed price or merging incompatible currencies.
export function changeDiscoveryOffer(cart:Cart,offer:Offer,delta:1|-1):Cart|null{
 const previous=cart[offer.id];
 const quantity=previous?draftQuantity(previous):0;
 if(quantity===null||quantity+delta<0||quantity+delta>10000)return null;
 if(delta===1){
  if(offer.orderingHoursOpen===false||(previous&&!sameOffer(previous,offer))||
   (offer.purchaseLimit!==undefined&&quantity+delta>offer.purchaseLimit)||
   Object.values(cart).some(line=>line.expected.currency!==offer.currency)||
   (!previous&&Object.keys(cart).length>=50))return null;
 }
 if(!previous&&delta===-1)return null;
 return editLine(cart,offer,String(quantity+delta));
}

export function reviewCart(cart:Cart,offers:Offer[]){
 const lines=Object.values(cart);
 const byId=new Map(offers.map(o=>[o.id,o]));
 const items:ReviewedCheckout['items']=[];
 const errors:Record<number,'missing'|'changed'|'quantity'|'hours'>={};
 const preparationNoteAllowed=new Map<number,string>();
 for(const line of lines){
  const offer=byId.get(line.itemId);
  const qty=draftQuantity(line);
  if(!offer){errors[line.itemId]='missing';continue}
  if(offer.orderingHoursOpen===false){errors[line.itemId]='hours';continue}
  if(!sameOffer(line,offer)){errors[line.itemId]='changed';continue}
  if(qty===null||qty<1||(offer.purchaseLimit!==undefined&&qty>offer.purchaseLimit)){errors[line.itemId]='quantity';continue}
  if(offer.preparationNoteAllowed&&offer.preparationNoteIdentityVersion)preparationNoteAllowed.set(line.itemId,offer.preparationNoteIdentityVersion);
  items.push({itemId:line.itemId,quantity:qty,expected:{...line.expected,...(offer.catalogIdentityVersion?{catalogIdentityVersion:offer.catalogIdentityVersion}:{})}});
 }
 const currency=items[0]?.expected.currency;
 const mixed=items.some(i=>i.expected.currency!==currency);
 const tooMany=lines.length>50;
 const lineTotals:Record<number,bigint>={};
 let sum=0n;
 for(const item of items){
  const amount=BigInt(item.quantity)*BigInt(item.expected.priceMinor);
  lineTotals[item.itemId]=amount;
  sum+=amount;
 }
 const overflow=sum>BigInt(Number.MAX_SAFE_INTEGER);
 const valid=lines.length>0&&Object.keys(errors).length===0&&!mixed&&!tooMany&&!overflow;
 return {lines,items,lineTotals,errors,preparationNoteAllowed,currency,mixed,tooMany,overflow,valid,total:valid?Number(sum):null};
}


// A bundle adds its actual offers in one draft update. Checkout still reviews
// prices and reserves the aggregated physical stock under server locks.
export function addBundleToCart(cart:Cart,bundle:import('@bthwani/api-client').PublicBundle):Cart|null{
 if(bundle.components.length<1)return null;
 let next={...cart};
 const currency=bundle.components[0]?.offer.currency;
 if(Object.values(cart).some(line=>line.expected.currency!==currency||draftQuantity(line)===null))return null;
 for(const {offer,quantity} of bundle.components){
  const previous=next[offer.id];
  if(offer.currency!==currency||(previous&&!sameOffer(previous,offer)))return null;
  const existing=previous?draftQuantity(previous):0;
  if(existing===null||quantity<1||!Number.isInteger(quantity))return null;
  const total=existing+quantity;
  if(total>10000||(offer.purchaseLimit!==undefined&&total>offer.purchaseLimit))return null;
  next=editLine(next,offer,String(total));
 }
 return Object.keys(next).length<=50?next:null;
}
