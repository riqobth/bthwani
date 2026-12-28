import {parseIntegerInput,type ReviewedCheckout} from '@bthwani/api-client';
import {draftQuantity,type Cart} from './cart';

type Items=ReviewedCheckout['items'];
export type BudgetQuantities=Record<number,string>;

export function matchesBudgetOffers(items:Items,preview:{
 currency:string;items:ReadonlyArray<{itemId:number;quantity:number;title:string;unit:string;priceMinor:number}>
}):boolean{
 return items.length>0&&preview.items.length===items.length&&items.every((item,index)=>{
  const current=preview.items[index],expected=item.expected;
  return !!current&&preview.currency===expected.currency&&current.itemId===item.itemId&&
   current.quantity===item.quantity&&current.title===expected.title&&current.unit===expected.unit&&
   current.priceMinor===expected.priceMinor;
 });
}

// Preserve the customer's current line order. Each suggested quantity is
// bounded by the reviewed quantity and the remaining merchandise budget.
export function suggestBudget(items:Items,budget:number):BudgetQuantities|null{
 if(!Number.isSafeInteger(budget)||budget<0||!items.length)return null;
 let remaining=BigInt(budget);
 const quantities:BudgetQuantities={};
 for(const item of items){
  const price=item.expected.priceMinor;
  if(!Number.isSafeInteger(price)||price<0||!Number.isInteger(item.quantity)||item.quantity<1||item.quantity>10000||
   Object.hasOwn(quantities,item.itemId))return null;
  const count=price===0?item.quantity:Number(remaining/BigInt(price)<BigInt(item.quantity)?
   remaining/BigInt(price):BigInt(item.quantity));
  quantities[item.itemId]=String(count);
  remaining-=BigInt(price)*BigInt(count);
 }
 return quantities;
}

export function budgetPlanTotal(items:Items,quantities:BudgetQuantities,budget:number):bigint|null{
 if(!Number.isSafeInteger(budget)||budget<0||Object.keys(quantities).length!==items.length)return null;
 let total=0n;
 for(const item of items){
  const raw=quantities[item.itemId];
  const count=raw===undefined?null:parseIntegerInput(raw,0,item.quantity);
  if(count===null||!Number.isSafeInteger(item.expected.priceMinor)||item.expected.priceMinor<0)return null;
  total+=BigInt(count)*BigInt(item.expected.priceMinor);
 }
 return total<=BigInt(budget)?total:null;
}

export function applyBudgetPlan(cart:Cart,items:Items,quantities:BudgetQuantities,budget:number):Cart|null{
 const total=budgetPlanTotal(items,quantities,budget);
 if(total===null||Object.keys(cart).length!==items.length)return null;
 const next:Cart={};
 for(const item of items){
  const line=cart[item.itemId],expected=item.expected;
  if(!line||draftQuantity(line)!==item.quantity||line.expected.title!==expected.title||
   line.expected.unit!==expected.unit||line.expected.priceMinor!==expected.priceMinor||
   line.expected.currency!==expected.currency)return null;
  const raw=quantities[item.itemId];
  const count=raw!==undefined?parseIntegerInput(raw,0,item.quantity):null;
  if(count===null)return null;
  if(count>0)next[item.itemId]={...line,raw:String(count)};
 }
 return Object.keys(next).length?next:null;
}
