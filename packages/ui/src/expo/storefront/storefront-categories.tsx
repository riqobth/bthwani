import {useState,type ReactNode} from 'react';
import {Pressable,ScrollView,Text,View} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {categoryIconDigest,isBuiltinProductCategoryIcon,type PublicProductCategory} from '@bthwani/api-client';
import {radii,spacing} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';
export type StoreOfferCollection='all'|'favorites'|'popular'|'newest'|'discounted';

function Chip({label,selected,icon,onPress}:{label:string;selected:boolean;icon:ReactNode;onPress:()=>void}){
 const theme=useDesignTheme();
 return <Pressable accessibilityRole="button" accessibilityLabel={label} accessibilityState={{selected}}
  aria-pressed={selected} onPress={onPress} style={({pressed})=>({minHeight:42,flexDirection:'row',alignItems:'center',
   gap:spacing.xs,paddingStart:selected?4:8,paddingEnd:14,paddingVertical:3,borderRadius:radii.pill,borderWidth:1,
   borderColor:selected?theme.storeAccent:theme.border,backgroundColor:selected?theme.storeAccent:pressed?theme.tint:theme.surface})}>
  <View style={{width:32,height:32,borderRadius:radii.pill,backgroundColor:selected?theme.surface:'transparent',
   alignItems:'center',justifyContent:'center'}}>{icon}</View>
  <Text style={{color:selected?theme.onBrand:theme.text,fontSize:14,fontWeight:'700'}}>{label}</Text>
 </Pressable>;
}

function CategoryChip({category,label,selected,imageUri,onPress}:{category:PublicProductCategory;label:string;
 selected:boolean;imageUri:(digest:string)=>string;onPress:()=>void}){
 const theme=useDesignTheme();
 const digest=categoryIconDigest(category.icon),uri=digest?imageUri(digest):undefined;
 const [failed,setFailed]=useState<string>();
 const icon=uri&&uri!==failed?<Image source={{uri}} contentFit="cover" cachePolicy="none" onError={()=>setFailed(uri)}
  style={{width:30,height:30,borderRadius:radii.pill}}/>:
  <Feather name={isBuiltinProductCategoryIcon(category.icon)&&category.icon!=='shirt'?category.icon:'grid'} size={18} color={theme.storeAccent}/>;
 return <Chip label={label} selected={selected} icon={icon} onPress={onPress}/>;
}

export function StoreCategoryNavigation({collection,categoryId,categories,imageUri,onCollection,onCategory}:{
 collection:StoreOfferCollection;categoryId:number|null;categories:{category:PublicProductCategory;path:string}[];
 imageUri:(digest:string)=>string;onCollection:(value:StoreOfferCollection)=>void;onCategory:(id:number|null)=>void;
}){
 const theme=useDesignTheme();
 const all=collection==='all'&&categoryId===null,favorites=collection==='favorites',popular=collection==='popular',newest=collection==='newest',discounted=collection==='discounted';
 return <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:spacing.sm,paddingVertical:spacing.xxs,paddingHorizontal:spacing.xs}}>
  <Chip label="المفضلة" selected={favorites} icon={<MaterialCommunityIcons name="heart" size={19} color={theme.favoriteAccent}/>}
   onPress={()=>onCollection('favorites')}/>
  <Chip label="الأكثر طلبًا" selected={popular} icon={<MaterialCommunityIcons name="fire" size={21} color={theme.popularAccent}/>}
   onPress={()=>onCollection('popular')}/>
  {categories.map(({category,path})=><CategoryChip key={category.id} category={category} label={path}
   selected={collection==='all'&&categoryId===category.id} imageUri={imageUri} onPress={()=>onCategory(category.id)}/>)}
  <Chip label="كل المنتجات" selected={all} icon={<Feather name="grid" size={18} color={theme.text}/>} onPress={()=>onCategory(null)}/>
  <Chip label="الأحدث" selected={newest} icon={<Feather name="clock" size={18} color={theme.text}/>}
   onPress={()=>onCollection('newest')}/>
  <Chip label="المخفضة" selected={discounted} icon={<Feather name="tag" size={18} color={theme.storeAccent}/>}
   onPress={()=>onCollection('discounted')}/>
 </ScrollView>;
}
