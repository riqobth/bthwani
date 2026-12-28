import {useState,type ReactNode} from 'react';
import {Pressable,ScrollView} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {categoryIconDigest,isBuiltinProductCategoryIcon,type PublicProductCategory} from '@bthwani/api-client';
import {Body} from '../components/primitives';
import {useDesignTheme} from '../theme/provider';
import {radii,spacing} from '@bthwani/design-system';
export type StoreOfferCollection='all'|'favorites'|'popular'|'newest'|'discounted';

function Chip({label,selected,icon,onPress}:{label:string;selected:boolean;icon:ReactNode;onPress:()=>void}){
 const theme=useDesignTheme();
 return <Pressable accessibilityRole="button" accessibilityLabel={label} accessibilityState={{selected}}
  aria-pressed={selected} onPress={onPress} style={({pressed})=>({minHeight:44,flexDirection:'row',alignItems:'center',
   gap:spacing.xs,paddingHorizontal:spacing.md,borderRadius:radii.pill,borderWidth:1,
   borderColor:selected?theme.action:theme.border,backgroundColor:selected?theme.action:pressed?theme.tint:theme.surface})}>
  {icon}<Body emphasis="strong" color={selected?'onAction':'text'}>{label}</Body>
 </Pressable>;
}

function CategoryChip({category,label,selected,imageUri,onPress}:{category:PublicProductCategory;label:string;
 selected:boolean;imageUri:(digest:string)=>string;onPress:()=>void}){
 const theme=useDesignTheme();
 const digest=categoryIconDigest(category.icon),uri=digest?imageUri(digest):undefined;
 const [failed,setFailed]=useState<string>();
 const color=selected?theme.onAction:theme.accent;
 const icon=uri&&uri!==failed?<Image source={{uri}} contentFit="cover" cachePolicy="none" onError={()=>setFailed(uri)}
  style={{width:26,height:26,borderRadius:radii.pill}}/>:
  <Feather name={isBuiltinProductCategoryIcon(category.icon)&&category.icon!=='shirt'?category.icon:'grid'} size={20} color={color}/>;
 return <Chip label={label} selected={selected} icon={icon} onPress={onPress}/>;
}

export function StoreCategoryNavigation({collection,categoryId,categories,imageUri,onCollection,onCategory}:{
 collection:StoreOfferCollection;categoryId:number|null;categories:{category:PublicProductCategory;path:string}[];
 imageUri:(digest:string)=>string;onCollection:(value:StoreOfferCollection)=>void;onCategory:(id:number|null)=>void;
}){
 const theme=useDesignTheme();
 const color=(selected:boolean)=>selected?theme.onAction:theme.accent;
 const all=collection==='all'&&categoryId===null,favorites=collection==='favorites',popular=collection==='popular',newest=collection==='newest',discounted=collection==='discounted';
 return <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:spacing.sm,paddingVertical:spacing.xxs}}>
  <Chip label="كل المنتجات" selected={all} icon={<Feather name="grid" size={20} color={color(all)}/>} onPress={()=>onCategory(null)}/>
  <Chip label="الأحدث" selected={newest} icon={<Feather name="clock" size={20} color={color(newest)}/>}
   onPress={()=>onCollection('newest')}/>
  <Chip label="المخفضة" selected={discounted} icon={<Feather name="tag" size={20} color={color(discounted)}/>}
   onPress={()=>onCollection('discounted')}/>
  <Chip label="المفضلة" selected={favorites} icon={<MaterialCommunityIcons name="heart" size={21} color={color(favorites)}/>}
   onPress={()=>onCollection('favorites')}/>
  <Chip label="الأكثر طلبًا" selected={popular} icon={<MaterialCommunityIcons name="fire" size={22} color={color(popular)}/>}
   onPress={()=>onCollection('popular')}/>
  {categories.map(({category,path})=><CategoryChip key={category.id} category={category} label={path}
   selected={collection==='all'&&categoryId===category.id} imageUri={imageUri} onPress={()=>onCategory(category.id)}/>)}
 </ScrollView>;
}
