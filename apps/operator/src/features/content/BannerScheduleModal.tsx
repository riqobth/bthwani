import { Alert, Form, Input, Modal, Typography } from 'antd';

type Props = {
  open: boolean;
  saving: boolean;
  windowStart: string;
  windowEnd: string;
  error: string;
  onChangeStart: (value: string) => void;
  onChangeEnd: (value: string) => void;
  onCancel: () => void;
  onSave: () => void;
};

export function BannerScheduleModal({
  open,
  saving,
  windowStart,
  windowEnd,
  error,
  onChangeStart,
  onChangeEnd,
  onCancel,
  onSave,
}: Props) {
  return (
    <Modal
      open={open}
      title="فترة نشر اللافتة"
      okText="حفظ الفترة"
      cancelText="إلغاء"
      confirmLoading={saving}
      onCancel={onCancel}
      onOk={onSave}
    >
      <Typography.Paragraph>الأوقات بالتوقيت العالمي UTC. اترك الحقل فارغاً لعدم تقييد الطرف المقابل.</Typography.Paragraph>
      <Form.Item label="بداية النشر" htmlFor="banner-window-start">
        <Input id="banner-window-start" type="datetime-local" step={1} value={windowStart} onChange={e => onChangeStart(e.target.value)} />
      </Form.Item>
      <Form.Item label="نهاية النشر" htmlFor="banner-window-end">
        <Input id="banner-window-end" type="datetime-local" step={1} value={windowEnd} onChange={e => onChangeEnd(e.target.value)} />
      </Form.Item>
      {error ? <Alert type="warning" showIcon title={error} /> : null}
    </Modal>
  );
}
