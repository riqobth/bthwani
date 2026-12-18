import * as Haptics from 'expo-haptics';
import {Platform} from 'react-native';

// Feedback is supplementary. A missing haptic engine must never affect a write.
export function confirmationFeedback():void{
 try{
  const effect=Platform.OS==='android'
   ?Haptics.performAndroidHapticsAsync(Haptics.AndroidHaptics.Confirm)
   :Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
  void effect.catch(()=>{});
 }catch{/* Haptics must never interrupt the confirmed action. */}
}
