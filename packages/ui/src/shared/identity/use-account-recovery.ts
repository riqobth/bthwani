import { useEffect, useRef, useState } from 'react';
import {
  consumeRecoveryFlow,
  productClient,
  rememberRecoveryFlow,
  ServiceError,
  type RecoveryFlow,
  type RecoverySettings,
} from '@bthwani/api-client';

type PendingLogout = { identityId: string; uncertain: boolean };

// Browser renderers share the recovery flow and its verified account binding.
export function useAccountRecovery() {
  const [client] = useState(() => productClient(window.location.origin, window.location.origin, 'browser'));
  const [flow, setFlow] = useState<RecoveryFlow>();
  const [settings, setSettings] = useState<RecoverySettings>();
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState(true);
  const [message, setMessage] = useState('');
  const [done, setDone] = useState(false);
  const [pendingLogout, setPendingLogout] = useState<PendingLogout>();
  const [uncertain, setUncertain] = useState(false);
  const writing = useRef(false);
  const binding = useRef<boolean | undefined>(undefined);
  const isSettings = window.location.pathname === '/settings';

  useEffect(() => {
    let active = true;
    const id = new URLSearchParams(window.location.search).get('flow');

    async function load() {
      try {
        if (isSettings) {
          if (!id) throw new ServiceError(400);
          if (binding.current === undefined) binding.current = consumeRecoveryFlow(id);
          if (!binding.current) throw new ServiceError(403);
          const next = await client.recoverySettings(id);
          if (active) setSettings(next);
        } else {
          const next = id ? await client.recoveryRead(id) : await client.recoveryStart();
          if (!active) return;
          setFlow(next);
          if (!id) window.history.replaceState(null, '', '/recovery?flow=' + encodeURIComponent(next.id));
        }
      } catch {
        if (active) {
          setMessage(isSettings
            ? 'انتهت جلسة الاستعادة أو تغيّر الحساب. ابدأ الاستعادة مجددًا.'
            : 'تعذّر بدء الاستعادة. إذا كنت مسجّلًا الدخول، سجّل الخروج أولًا ثم أعد المحاولة.');
        }
      } finally {
        if (active) setBusy(false);
      }
    }

    void load();
    return () => { active = false; };
  }, [client, isSettings]);

  async function send() {
    if (!flow || writing.current || !email.trim()) return;
    writing.current = true;
    setBusy(true);
    setMessage('');
    try {
      setFlow(await client.recoverySend(flow, email.trim()));
      setEmail('');
    } catch {
      setMessage('تعذّر تأكيد إرسال الرمز. ابدأ الاستعادة مجددًا إذا لم يصلك رمز.');
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }

  async function verify() {
    if (!flow || writing.current || !/^\d{6,12}$/.test(code)) return;
    writing.current = true;
    setBusy(true);
    setMessage('');
    try {
      const id = await client.recoveryVerify(flow, code);
      rememberRecoveryFlow(id);
      window.location.replace('/settings?flow=' + encodeURIComponent(id));
    } catch {
      setMessage('تعذّر التحقق من الرمز. تحقّق منه أو ابدأ الاستعادة مجددًا.');
    } finally {
      setCode('');
      writing.current = false;
      setBusy(false);
    }
  }

  async function finishLogout(pending: PendingLogout) {
    try {
      await client.logoutRecoveredIdentity(pending.identityId);
      setUncertain(pending.uncertain);
      setDone(true);
      setPendingLogout(undefined);
      setMessage('');
    } catch {
      setMessage('لم يتأكد إنهاء جلسة الاستعادة. أعد المحاولة قبل تسجيل الدخول.');
    }
  }

  async function retryLogout() {
    if (!pendingLogout || writing.current) return;
    writing.current = true;
    setBusy(true);
    setMessage('');
    try {
      await finishLogout(pendingLogout);
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }

  async function save() {
    if (!settings || writing.current || !password || password !== confirm) return;
    writing.current = true;
    setBusy(true);
    setMessage('');
    let uncertain = false;
    try {
      await client.recoveryPassword(settings, password);
    } catch (error) {
      if (error instanceof ServiceError && error.status === 400) {
        // Refresh the CSRF token only for the same verified identity.
        try {
          setSettings(await client.recoverySettings(settings.id, settings.identityId));
          setMessage('لم يقبل مزوّد الهوية كلمة المرور. اختر كلمة مرور أقوى وحاول مجددًا.');
        } catch {
          setSettings(undefined);
          setMessage('انتهت جلسة الاستعادة أو تغيّر الحساب. ابدأ الاستعادة مجددًا.');
        } finally {
          setPassword('');
          setConfirm('');
          writing.current = false;
          setBusy(false);
        }
        return;
      }
      uncertain = true;
    }

    const pending = { identityId: settings.identityId, uncertain };
    setPendingLogout(pending);
    setSettings(undefined);
    setPassword('');
    setConfirm('');
    try {
      await finishLogout(pending);
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }

  return {
    isSettings, flow, settings, email, setEmail, code, setCode, password, setPassword,
    confirm, setConfirm, busy, message, done, pendingLogout, uncertain, send, verify, retryLogout, save,
  };
}
