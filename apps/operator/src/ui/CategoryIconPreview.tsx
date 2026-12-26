import {categoryIconDigest,isBuiltinDiscoveryCategoryIcon,type DiscoveryCategoryIcon} from '@bthwani/api-client';
import {categoryIconPaths} from './category-icon-paths';

export function CategoryIconPreview({name,size=22,imageUri}:{name:DiscoveryCategoryIcon;size?:number;imageUri?:(digest:string)=>string}){
 const digest=categoryIconDigest(name);
 if(digest&&imageUri)return <img aria-hidden="true" alt="" src={imageUri(digest)} width={size} height={size}
  style={{objectFit:'contain',flexShrink:0,verticalAlign:'middle'}}/>;
 const icon=categoryIconPaths[isBuiltinDiscoveryCategoryIcon(name)?name:'grid'];
 return <svg aria-hidden="true" width={size} height={size} viewBox="0 0 512 512" fill="currentColor"
  style={{flexShrink:0,verticalAlign:'middle'}}>
  <path d={icon.path} transform={`translate(0,${icon.ascent}) scale(1,-1)`}/>
 </svg>;
}
