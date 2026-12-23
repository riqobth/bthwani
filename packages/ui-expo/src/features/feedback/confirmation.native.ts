import * as Haptics from 'expo-haptics';
import {Platform} from 'react-native';

// Feedback is supplementary. A missing haptic engine must never affect a write.
export function confirmationFeedback():void{
 void Promise.resolve().then(()=>Platform.OS==='android'
   ?Haptics.performAndroidHapticsAsync(Haptics.AndroidHaptics.Confirm)
   :Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success)).catch(()=>{});
}
