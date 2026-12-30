// Local synthetic test. Provide API_URL, ORDER_ID, SESSION_TOKEN, IMAGE_FILE, RUN_ID and optionally PRODUCT_ID.
import http from 'k6/http';
import {check} from 'k6';
import encoding from 'k6/encoding';

const image=encoding.b64encode(open(__ENV.IMAGE_FILE,'b'));
const product=__ENV.PRODUCT_ID;
const url=__ENV.API_URL+(product?'/me/orders/'+__ENV.ORDER_ID+'/products/'+product+'/review-photo':'/me/order-review-photos/'+__ENV.ORDER_ID);
if(!/^[0-9a-f]{8}$/.test(__ENV.RUN_ID)||!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(__ENV.API_URL)||!/^\d+$/.test(__ENV.ORDER_ID)||product&&!/^\d+$/.test(product))
 throw Error('A loopback API and synthetic order are required');
export const options={vus:2,duration:'5s',thresholds:{http_req_failed:['rate==0'],http_req_duration:['p(95)<1000'],checks:['rate==1']}};
export default function(){
 const headers={'X-Session-Token':__ENV.SESSION_TOKEN,'Content-Type':'application/json'};
 const read=http.get(url,{headers});
 if(!check(read,{'authorized state':r=>r.status===200}))return;
 const state=read.json(),suffix=String(__VU*1000000+__ITER).padStart(12,'0');
 const body=JSON.stringify({action:'upload',requestId:__ENV.RUN_ID+'-0000-4000-8000-'+suffix,
  revision:state.revision,textRevision:state.textRevision,base64:image,...(product?{consent:true}:{})});
 const write=http.put(url,body,{headers,responseCallback:http.expectedStatuses(200,409)});
 check(write,{'saved or concurrent conflict':r=>r.status===200||r.status===409});
}
