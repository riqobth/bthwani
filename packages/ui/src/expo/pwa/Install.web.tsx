import {Body,Button,Stack} from '../components/primitives';
import {useEffect,useState} from 'react';

type InstallPrompt = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{outcome: 'accepted' | 'dismissed'}>;
};

export function PwaInstall({label="تثبيت بثواني"}: {label?: string}) {
  const [prompt,setPrompt]=useState<InstallPrompt|null>(null);
  const [ios,setIos]=useState(false);
  const [instructions,setInstructions]=useState(false);
  useEffect(()=>{
    const standalone=window.matchMedia('(display-mode: standalone)').matches ||
      (navigator as Navigator & {standalone?:boolean}).standalone===true;
    const appleMobile=/iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform==='MacIntel' && navigator.maxTouchPoints>1);
    setIos(appleMobile&&!standalone);
    function available(event:Event) {
      event.preventDefault();
      setPrompt(event as InstallPrompt);
    }
    function installed() {setPrompt(null);setIos(false);setInstructions(false);}
    window.addEventListener('beforeinstallprompt',available);
    window.addEventListener('appinstalled',installed);
    return ()=>{
      window.removeEventListener('beforeinstallprompt',available);
      window.removeEventListener('appinstalled',installed);
    };
  },[]);
  if (!prompt&&!ios) return null;
  async function install() {
    if (!prompt) {setInstructions(!instructions);return;}
    setPrompt(null);
    try {await prompt.prompt();await prompt.userChoice;} catch {
      // The browser may revoke the prompt before it is used.
    }
  }
  return <Stack gap="xs">
    <Button variant="secondary" onPress={()=>{void install();}}>{label}</Button>
    {instructions?<Body>في Safari اضغط زر المشاركة ثم «إضافة إلى الشاشة الرئيسية».</Body>:null}
  </Stack>;
}
