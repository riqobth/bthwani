import { useState } from 'react';
import { Alert, Button, Modal, Space, Typography } from 'antd';

import { mapLinks, validMapPoint, type Point } from './route-map';

export function RouteMapPreview({ points }: { points: Point[] }) {
  const [selected, setSelected] = useState<Point | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const available = points.filter(validMapPoint);
  const localSimulation = import.meta.env.DEV && typeof window !== 'undefined' &&
    ['http://operator.localhost:60279','http://localhost:61103','http://127.0.0.1:61103',
      'http://localhost:13000','http://127.0.0.1:13000'].includes(window.location.origin);
  const key = import.meta.env.VITE_GOOGLE_MAPS_BROWSER_KEY as string | undefined;
  // The locally provisioned browser key is restricted to these origins.
  const localOrigin = typeof window !== 'undefined' &&
    ['http://localhost:13000', 'http://127.0.0.1:13000'].includes(window.location.origin);
  const canEmbed = Boolean(key && (!import.meta.env.DEV || localOrigin ||
    import.meta.env.VITE_GOOGLE_MAPS_BROWSER_ORIGIN_CONFIGURED === 'true'));
  const links = selected && validMapPoint(selected) ? mapLinks(selected.latitude, selected.longitude, key ?? '') : null;
  function close() { setSelected(null); setConfirmed(false); }
  if (!available.length) return null;
  return <>
    <Space wrap>{available.map(point => <Button key={point.label} size="small"
      onClick={() => { setConfirmed(false); setSelected(point); }}>خريطة {point.label}</Button>)}</Space>
    <Modal open={Boolean(selected)} title={`خريطة ${selected?.label ?? ''}`}
      onCancel={close} footer={null} destroyOnHidden width={680}>
      {localSimulation && selected ? <Typography.Text>
        موقع تجريبي · {selected.latitude}, {selected.longitude}
      </Typography.Text> : !confirmed ? <Space orientation="vertical">
        <Typography.Text>سيُرسل موقع هذه النقطة إلى خرائط Google لعرضها. هل تريد المتابعة؟</Typography.Text>
        <Button type="primary" onClick={() => setConfirmed(true)}>عرض الخريطة</Button>
      </Space> : links ? <Space orientation="vertical" style={{ width: '100%' }}>
        {canEmbed ? <iframe title={`خريطة ${selected?.label ?? ''}`} src={links.embed}
          referrerPolicy="strict-origin-when-cross-origin" allowFullScreen
          style={{ width: '100%', height: 360, border: 0 }} /> :
          <Alert type="info" showIcon title="معاينة الخريطة غير مهيأة لهذا العنوان. يمكنك فتح النقطة في خرائط Google." />}
        <Button href={links.external} target="_blank" rel="noopener noreferrer">فتح خرائط Google</Button>
      </Space> : null}
    </Modal>
  </>;
}
