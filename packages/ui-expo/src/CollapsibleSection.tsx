import {useState,type ReactNode} from 'react';
import {Collapsible,Host} from '@expo/ui';
import {View} from 'react-native';
import {radii,spacing} from '@bthwani/design-tokens';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from './theme/provider';

type CollapsibleSectionProps={
 label:string;
 defaultOpen?:boolean;
 open?:boolean;
 onOpenChange?:(open:boolean)=>void;
 children:ReactNode;
};

export function CollapsibleSection({label,defaultOpen=false,open,onOpenChange,children}:CollapsibleSectionProps){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typography=useDesignTypography();
 const [internalOpen,setInternalOpen]=useState(defaultOpen);
 const isOpen=open??internalOpen;
 function handleOpenChange(next:boolean){
  if(open===undefined)setInternalOpen(next);
  onOpenChange?.(next);
 }
 return <View style={{
  backgroundColor:theme.surface,
  borderColor:theme.border,
  borderWidth:1,
  borderRadius:radii.card,
  overflow:'hidden',
 }}>
  <Host matchContents={{vertical:true}} style={{width:'100%'}} ignoreSafeArea="all"
   colorScheme={scheme} seedColor={theme.accent} layoutDirection="rightToLeft">
   <Collapsible isOpen={isOpen} onOpenChange={handleOpenChange} label={label}
    labelStyle={{...typography('strong'),color:theme.text}}>
    <View style={{paddingTop:spacing.xs,gap:spacing.sm}}>
     {children}
    </View>
   </Collapsible>
  </Host>
 </View>;
}
