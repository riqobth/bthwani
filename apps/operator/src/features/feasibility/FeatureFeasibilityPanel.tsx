import {useState} from 'react';
import type {ProductClient,Session} from '@bthwani/api-client';
import {useNavigate} from 'react-router';
import {Alert,Button,Radio,Space} from 'antd';
import {grid} from './StudyFields';
import {WheelStudy} from '../promotions/prize-wheel/WheelStudy';
import {ClassifiedStudy} from './classified-listings/ClassifiedStudy';
import {IntelligenceStudy} from './intelligence/IntelligenceStudy';

export function FeatureFeasibilityPanel({client,session,onUnauthorized,onForbidden}:{client:ProductClient;session:Session;onUnauthorized:()=>void;onForbidden:()=>void}) {
  const navigate=useNavigate();
  const [study, setStudy] = useState<'wheel' | 'classified' | 'intelligence'>('wheel');
  return <section aria-label="دراسات الجدوى"><Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Alert type="info" showIcon title="وضع التطوير المحلي التجريبي (القرار #298)"
      description="اشتراكات التوصيل وعجلة الجوائز مفعّلتان محليًا للتجربة الكاملة بقيم افتراضية معلنة. يبقى التفعيل التجاري الفعلي بأسعار وأموال حقيقية مشروطًا باعتماد المالك الصريح." />
    <Radio.Group aria-label="نوع الدراسة" style={{ width: '100%' }} value={study} onChange={event => setStudy(event.target.value)}>
      <div style={grid}>
        <Radio value="wheel">عجلة الجوائز</Radio>
        <Radio value="classified">الإعلانات المبوبة</Radio>
        <Radio value="intelligence">الذكاء المدفوع</Radio>
      </div>
    </Radio.Group>
    <Button onClick={()=>navigate('/delivery-subscriptions')}>فتح اشتراكات التوصيل في التسويق</Button>
    <div hidden={study !== 'wheel'}><WheelStudy client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/></div>
    <div hidden={study !== 'classified'}><ClassifiedStudy /></div>
    <div hidden={study !== 'intelligence'}><IntelligenceStudy /></div>
  </Space></section>;
}
