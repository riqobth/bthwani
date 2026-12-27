import {useState} from 'react';
import {Alert,Button,Card,Input,Select,Space,Typography} from 'antd';
import {Field,attempt,grid} from '../../ui/StudyFields';
import {changeListing,createListing,listingCategories,type Listing,type ListingAction,type ListingCategory} from './classified-listing-study';

const categoryLabels: Record<ListingCategory, string> = {
  goods: 'سلع', vehicles: 'مركبات', property: 'عقارات', services: 'خدمات',
};
const stateLabels: Record<Listing['state'], string> = {
  draft: 'مسودة', pending: 'بانتظار المراجعة', published: 'منشور تجريبيًا', rejected: 'معاد للتعديل', expired: 'منتهي',
};
export function ClassifiedStudy() {
  const [title, setTitle] = useState('دراجة للبيع');
  const [city, setCity] = useState('الرياض');
  const [category, setCategory] = useState<ListingCategory>('goods');
  const [listing, setListing] = useState<Listing | null>(null);
  const [day, setDay] = useState(0);
  const [error, setError] = useState('');
  const editable = !listing || listing.state === 'draft' || listing.state === 'rejected';
  function save() {
    attempt(() => createListing({ title, city, category }, listing?.expiresDay ?? day + 7), setListing, setError);
  }
  function action(kind: ListingAction) {
    if (listing) attempt(() => changeListing(listing, kind, day), setListing, setError);
  }
  function reset() { setListing(null); setDay(0); setTitle('دراجة للبيع'); setCity('الرياض'); setCategory('goods'); setError(''); }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>إعلان مستقل عن سلة المتجر. يراجعه المشغّل قبل ظهوره، ويستقبل استفسارات حتى انتهاء المدة. لا تنشئ التجربة عملية شراء أو تنشر بيانات عامة.</Typography.Paragraph>
    <div style={grid}>
      <Field label="عنوان الإعلان" id="listing-title"><Input id="listing-title" value={title} disabled={!editable}
        maxLength={100} onChange={event => setTitle(event.target.value)} /></Field>
      <Field label="المدينة" id="listing-city"><Input id="listing-city" value={city} disabled={!editable}
        maxLength={60} onChange={event => setCity(event.target.value)} /></Field>
      <Field label="الفئة" id="listing-category"><Select id="listing-category" value={category} disabled={!editable}
        style={{ width: '100%' }} options={listingCategories.map(value => ({ value, label: categoryLabels[value] }))}
        onChange={setCategory} /></Field>
    </div>
    {listing ? <Card size="small" title={listing.title}>
      <Space orientation="vertical"><span>{stateLabels[listing.state]} · {categoryLabels[listing.category]} · {listing.city}</span>
        <span>اليوم {day} من 7 · الاستفسارات {listing.inquiries}</span></Space>
    </Card> : null}
    <Space wrap>
      {editable ? <Button type="primary" onClick={save}>حفظ المسودة</Button> : null}
      {listing?.state === 'draft' ? <Button onClick={() => action('submit')}>إرسال للمراجعة</Button> : null}
      {listing?.state === 'pending' ? <><Button type="primary" onClick={() => action('approve')}>قبول المشغّل</Button>
        <Button danger onClick={() => action('reject')}>إعادة للتعديل</Button></> : null}
      {listing?.state === 'published' && day < listing.expiresDay ? <Button onClick={() => action('inquire')}>إرسال استفسار تجريبي</Button> : null}
      {listing?.state === 'published' && day < listing.expiresDay ? <Button onClick={() => { setDay(listing.expiresDay); setError(''); }}>الانتقال إلى انتهاء المدة</Button> : null}
      {listing?.state === 'published' && day >= listing.expiresDay ? <Button onClick={() => action('expire')}>إنهاء الإعلان</Button> : null}
      <Button onClick={reset}>إعادة التجربة</Button>
    </Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
  </Space>;
}
