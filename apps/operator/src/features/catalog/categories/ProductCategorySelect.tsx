import {Select} from 'antd';
import {productCategoryTree,type ProductCategory} from '@bthwani/api-client';

export function ProductCategorySelect({categories,value,onChange,disabled,id}:{
 categories:ProductCategory[]|null;value?:number|null;onChange?:(value:number)=>void;disabled?:boolean;id?:string
}){
 return <Select id={id} aria-label="تصنيف المنتج" style={{width:'100%'}} loading={categories===null}
  disabled={disabled||categories===null} showSearch={{optionFilterProp:'label'}} placeholder="اختر تصنيف المنصة"
  value={value??undefined} onChange={onChange}
  options={productCategoryTree(categories??[]).filter(({category})=>category.active)
   .map(({category,path})=>({value:category.id,label:path}))}/>;
}
