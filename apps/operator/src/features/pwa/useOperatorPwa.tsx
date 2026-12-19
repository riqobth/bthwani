import {Button,Popover} from 'antd';
import {useEffect,useState} from 'react';

type InstallPrompt = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{outcome: 'accepted' | 'dismissed'}>;
};

export function useOperatorPwa() {
  const [prompt,setPrompt]=useState<InstallPrompt|null>(null);
  const [ios,setIos]=useState(false);
  useEffect(()=>{
    if (import.meta.env.PROD && 'serviceWorker' in navigator) {
      void navigator.serviceWorker.register('/sw.js').catch(error=>{
        console.warn('Operator service worker registration failed',error);
      });
    }
    const standalone=window.matchMedia('(display-mode: standalone)').matches ||
      (navigator as Navigator & {standalone?:boolean}).standalone===true;
    const appleMobile=/iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform==='MacIntel' && navigator.maxTouchPoints>1);
    setIos(appleMobile&&!standalone);
    function available(event:Event) {
      event.preventDefault();
      setPrompt(event as InstallPrompt);
    }
    function installed() {setPrompt(null);setIos(false);}
    window.addEventListener('beforeinstallprompt',available);
    window.addEventListener('appinstalled',installed);
    return ()=>{
      window.removeEventListener('beforeinstallprompt',available);
      window.removeEventListener('appinstalled',installed);
    };
  },[]);

  async function install() {
    if (!prompt) return;
    setPrompt(null);
    try {await prompt.prompt();await prompt.userChoice;} catch {
      // The browser may revoke the prompt before it is used.
    }
  }

  if (prompt) return <Button onClick={()=>void install()}>تثبيت بثواني للمشغّل</Button>;
  if (ios) return <Popover content="في Safari اضغط المشاركة ثم «إضافة إلى الشاشة الرئيسية».">
    <Button>تثبيت بثواني للمشغّل</Button>
  </Popover>;
  return null;
}
