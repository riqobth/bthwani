import { Body } from '@bthwani/ui-expo/components';

export function NextOpening({ instant }: { instant: string | undefined }) {
 if (!instant) return null;
 const label = new Intl.DateTimeFormat('ar', {
  timeZone: 'Asia/Aden', weekday: 'long', day: 'numeric', month: 'long',
  hour: 'numeric', minute: '2-digit',
 }).format(new Date(instant));
 return <Body color="muted">الفتح المتوقع {label} بتوقيت عدن</Body>;
}
