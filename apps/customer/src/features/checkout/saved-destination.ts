import type {CustomerAddress} from '@bthwani/api-client';

// Only retain the saved identity while its destination still matches the
// current owned record. Labels and default preferences do not affect delivery.
export function savedDestinationAvailable(selected:CustomerAddress,addresses:CustomerAddress[]){
 const current=addresses.find(address=>address.id===selected.id);
 return !!current&&current.serviceAreaActive&&current.serviceAreaId===selected.serviceAreaId&&
  current.address===selected.address&&current.recipientName===selected.recipientName&&
  (current.latitude??null)===(selected.latitude??null)&&(current.longitude??null)===(selected.longitude??null);
}
