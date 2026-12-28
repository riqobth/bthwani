import type {CatalogItem} from '@bthwani/api-client';
import type {GTINAccess} from './GTINLookup';

export type BarcodeLabelProps={item:CatalogItem;access:GTINAccess};

// Browser printing is available in the web renderer.
export function BarcodeLabel(_props:BarcodeLabelProps){return null}
