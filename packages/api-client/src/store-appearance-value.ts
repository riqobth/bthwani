import type {components} from './generated/api.generated';
export type StoreAppearance=components['schemas']['StoreAppearance'];
export function validStoreAppearance(v:unknown):v is StoreAppearance{
 if(!v||typeof v!=='object'||!('template' in v)||!('accent' in v)||Object.keys(v).length!==2||(v.template!=='classic'&&v.template!=='featured')||
  typeof v.accent!=='string'||!/^#[0-9A-F]{6}$/.test(v.accent))return false;
 return true;
}
