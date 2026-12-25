import { Alert, Card, Space, Typography } from "antd";

export function GlobalShoppingPanel() {
  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      <Alert
        type="info"
        showIcon
        title="التسوق العالمي المساعد — وضع تجريبي (دون شراء خارجي حقيقي)"
      />
      <Card title="إدارة طلبات التسوق العالمي المساعد">
        <Typography.Paragraph>
          تُدار طلبات التسوق العالمي المساعد بشكل منفصل عن نقل الطرود العادي، وتشمل إصدار العرض المفصّل،
          قبول العميل قبل انتهاء الصلاحية، تسجيل نتائج الشراء غير المحسومة (unknown)، الاستلام في المركز،
          والتوزيع المحلي المجمّع.
        </Typography.Paragraph>
        <Typography.Text type="secondary">
          المهاجرات 00291–00293 ومحولات SQL جاهزة ومتحقق منها؛ ربط عمليات إدارة المشغل التفصيلية قيد الاستكمال.
        </Typography.Text>
      </Card>
    </Space>
  );
}
