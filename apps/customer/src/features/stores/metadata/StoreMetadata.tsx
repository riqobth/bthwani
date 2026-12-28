import type { PublishedStore } from '@bthwani/api-client';

// Native applications do not publish browser metadata.
export function StoreMetadata(_props:{store?:Pick<PublishedStore,'searchMetadata'>}){
 return null;
}
