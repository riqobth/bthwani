import type {ComponentProps} from 'react';
import type Feather from '@expo/vector-icons/Feather';
import {BottomSheet} from '@expo/ui';
import {ScrollView,useWindowDimensions,View} from 'react-native';
import {spacing} from '@bthwani/design-system';
import {AccountMenuRow} from '../components/AccountMenuRow';
import {Body,Button,SectionTitle,Stack} from '../components/primitives';
import {useDesignTheme} from '../theme/provider';

export type NavigationDirectoryGroup<T extends string>={
 label:string;
 items:readonly (readonly [T,string,ComponentProps<typeof Feather>['name']])[];
};

export function NavigationDirectory<T extends string>({visible,groups,current,disabled=false,onClose,onSelect}:{
 visible:boolean;groups:readonly NavigationDirectoryGroup<T>[];current:T;disabled?:boolean;
 onClose:()=>void;onSelect:(id:T)=>void;
}){
 const theme=useDesignTheme(),{height}=useWindowDimensions();
 return <BottomSheet isPresented={visible} onDismiss={onClose} snapPoints={['full']}
  containerColor={theme.canvas} contentColor={theme.text} contentPadding={spacing.lg}>
  <View style={{height:Math.max(180,height*0.88),gap:spacing.md}}>
   <SectionTitle>المزيد</SectionTitle>
   <ScrollView style={{flex:1}} keyboardShouldPersistTaps="handled" contentContainerStyle={{gap:spacing.lg}}>
    {groups.map(group=><Stack key={group.label} gap="sm">
     <Body emphasis="strong" color="muted">{group.label}</Body>
     {group.items.map(([id,label,icon])=><AccountMenuRow key={id} label={label} icon={icon} selected={id===current}
      disabled={disabled} onPress={()=>onSelect(id)}/>)}
    </Stack>)}
   </ScrollView>
   <Button variant="secondary" onPress={onClose}>إغلاق المزيد</Button>
  </View>
 </BottomSheet>;
}
