import type {ShoppingFinanceEvidencePage} from '@bthwani/api-client';

// Finance returns a bounded page in descending evidence-ID order. A return
// never establishes a payable obligation.
export function shoppingAttention(page:ShoppingFinanceEvidencePage){
 const eligible=page.items.filter(item=>item.outcome==='delivered'&&item.settlementState==='policy_required');
 return {items:eligible.slice(0,5),more:page.next!==null||eligible.length>5};
}
