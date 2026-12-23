import { Card, Space, Tag, Typography } from 'antd';
import type { ApplicationAppearance, ApplicationAppearanceState } from '@bthwani/api-client';

// This comparison uses a synthetic saved preference and never changes account data.
function Scenario({ title, value }: { title: string; value: ApplicationAppearance }) {
  return (
    <div>
      <Typography.Text strong>{title}</Typography.Text>{' '}
      <Tag color={value.personalAllowed ? 'success' : 'default'}>
        {value.personalAllowed ? 'التخصيص مسموح' : 'التخصيص موقوف'}
      </Tag>
      <div>تاجر لديه لون شخصي #176344: <Typography.Text code>{value.personalAllowed ? '#176344' : value.accent}</Typography.Text></div>
      <div>تاجر دون لون شخصي: <Typography.Text code>{value.accent}</Typography.Text></div>
    </div>
  );
}

export function PersonalizationComparison({ data, draft }: { data: ApplicationAppearanceState; draft: ApplicationAppearance }) {
  return (
    <Card size="small" title="أثر سياسة التخصيص">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text type="secondary">أمثلة ببيانات تجريبية. تسري المسودة بعد النشر، وتبقى التفضيلات الشخصية محفوظة عند إيقاف التخصيص.</Typography.Text>
        <Scenario title={`المنشور · ${data.publishedRevision ?? 'الافتراضي'}`} value={data.published} />
        <Scenario title="المسودة الحالية" value={draft} />
      </Space>
    </Card>
  );
}
