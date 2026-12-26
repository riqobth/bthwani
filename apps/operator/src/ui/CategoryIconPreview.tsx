import type {DiscoveryCategoryIcon} from '@bthwani/api-client';
import {categoryIconPaths} from './category-icon-paths';

export function CategoryIconPreview({name,size=22}:{name:DiscoveryCategoryIcon;size?:number}){
 const icon=categoryIconPaths[name];
 return <svg aria-hidden="true" width={size} height={size} viewBox="0 0 512 512" fill="currentColor"
  style={{flexShrink:0,verticalAlign:'middle'}}>
  <path d={icon.path} transform={`translate(0,${icon.ascent}) scale(1,-1)`}/>
 </svg>;
}
