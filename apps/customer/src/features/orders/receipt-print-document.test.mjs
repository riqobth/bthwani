import assert from 'node:assert/strict';
import test from 'node:test';
import {receiptPrintDocument} from './receipt-print-document.ts';

test('prints Arabic RTL and escapes order data as text',()=>{
 const html=receiptPrintDocument('طلب 12\n<script>alert("x")</script> & item');
 assert.match(html,/lang="ar" dir="rtl"/);
 assert.match(html,/&lt;script&gt;alert\(&quot;x&quot;\)&lt;\/script&gt; &amp; item/);
 assert.doesNotMatch(html,/<script>/);
 assert.match(html,/<p>طلب 12<\/p><p>/);
});
