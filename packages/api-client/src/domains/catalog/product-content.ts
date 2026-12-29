import type {components} from '../../generated/api.generated';
import {record} from '../../validation/primitives';
import {ServiceError} from '../../service-error';

export type ProductContent=components['schemas']['ProductContent'];
export const emptyProductContent:ProductContent={nameEn:'',descriptionAr:'',descriptionEn:''};

export function validProductContent(value:unknown):value is ProductContent {
 if(!record(value)||Object.keys(value).length!==3)return false;
 for(const key of ['nameEn','descriptionAr','descriptionEn'] as const){
  const text=value[key],limit=key==='nameEn'?120:2000;
  if(typeof text!=='string'||Array.from(text).length>limit||text.trim()!==text||
   Array.from(text).some(c=>/\p{Cc}/u.test(c)&&!(key!=='nameEn'&&c==='\n')||c==='\uFFFD'))return false;
 }
 return true;
}
export function parseProductContent(value:unknown):ProductContent|undefined{
 if(value===undefined)return undefined;
 if(!validProductContent(value))throw new ServiceError(503);
 return value;
}
