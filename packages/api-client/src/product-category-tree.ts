import type {PublicProductCategory,ProductCategoryIcon} from './contracts';

export const productCategoryIcons:readonly ProductCategoryIcon[]=[
 'grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet',
 'book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt',
 'star','tool','layers','music','camera','tag',
];
export function isProductCategoryIcon(value:unknown):value is ProductCategoryIcon{
 return typeof value==='string'&&productCategoryIcons.some(icon=>icon===value);
}

type CategoryNode=Pick<PublicProductCategory,'id'|'parentId'|'sortOrder'|'nameAr'>;
export function productCategoryTree<T extends CategoryNode>(categories:readonly T[]){
 const children=new Map<number|null,T[]>();
 for(const category of categories){
  const siblings=children.get(category.parentId)??[];
  siblings.push(category);children.set(category.parentId,siblings);
 }
 for(const siblings of children.values())siblings.sort((a,b)=>a.sortOrder-b.sortOrder||a.id-b.id);
 const rows:{category:T;depth:number;path:string}[]=[];
 const seen=new Set<number>();
 const stack=(children.get(null)??[]).slice().reverse().map(category=>({category,depth:0,path:''}));
 while(stack.length){
  const item=stack.pop()!;
  if(seen.has(item.category.id))continue;
  seen.add(item.category.id);
  const path=item.path?item.path+' / '+item.category.nameAr:item.category.nameAr;
  rows.push({...item,path});
  for(const child of (children.get(item.category.id)??[]).slice().reverse()){
   stack.push({category:child,depth:item.depth+1,path});
  }
 }
 return rows;
}

export function categoryIsWithin(id:number,ancestor:number,categories:readonly CategoryNode[]){
 const byId=new Map(categories.map(c=>[c.id,c]));
 const seen=new Set<number>();
 let current:number|null=id;
 while(current!==null&&!seen.has(current)){
  if(current===ancestor)return true;
  seen.add(current);current=byId.get(current)?.parentId??null;
 }
 return false;
}
