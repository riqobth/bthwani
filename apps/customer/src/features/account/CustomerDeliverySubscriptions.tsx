import {Banner,Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {router} from 'expo-router';

export function CustomerDeliverySubscriptions(){
 return <Stack gap="md" testID="customer-subscriptions">
  <Card>
   <SectionTitle>اشتراك التوصيل</SectionTitle>
   <Banner tone="info" role="status">لا توجد باقات توصيل متاحة للاشتراك حاليًا.</Banner>
   <Body color="muted">يمكنك متابعة الطلب بالطريقة المعتادة وتظهر رسوم التوصيل عند مراجعة الطلب.</Body>
   <Button onPress={()=>router.replace({pathname:'/',params:{browse:'1'}})}>تصفح المتاجر</Button>
  </Card>
  <Card>
   <SectionTitle>ما الذي توضحه الباقة؟</SectionTitle>
   <Body>عند إتاحة باقة معتمدة، ستظهر مدة الاشتراك والمتاجر والتوصيلات المشمولة والحد الأدنى للطلب.</Body>
   <Body color="muted">ستظهر أيضًا رسوم الباقة وشروط الإلغاء والتجديد قبل الموافقة. فتح هذه الصفحة لا ينشئ اشتراكًا أو دفعة.</Body>
  </Card>
 </Stack>;
}
