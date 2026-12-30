import {formatMoney,type RideFareEstimate} from '@bthwani/api-client';
import {Body,Row,Stack} from '@bthwani/ui/components';

export function RideFareEstimateBreakdown({estimate,forOffer=false}:{estimate:RideFareEstimate;forOffer?:boolean}){
 return (
        <Stack gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
          <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
            <Body emphasis="strong">الأجرة التقديرية</Body>
            <Body emphasis="strong" color="accent">
              {formatMoney(estimate.estimatedTotalMinor, estimate.currency)}
            </Body>
          </Row>
          <Body size="caption" color="muted">{estimate.basisSummary}</Body>
          <Body size="caption" color="muted">
            {`أجرة بداية: ${formatMoney(estimate.baseFareMinor, estimate.currency)} · المسافة: ${estimate.distanceKm.toFixed(2)} كم × ${formatMoney(estimate.perKmRateMinor, estimate.currency)} = ${formatMoney(estimate.distanceFareMinor, estimate.currency)}`}
          </Body>
          {estimate.minimumApplied ? (
            <Body size="caption" color="muted">
              {`طُبّق الحد الأدنى للأجرة: ${formatMoney(estimate.minimumFareMinor, estimate.currency)}`}
            </Body>
          ) : null}
          <Body size="caption" color="warning">
            {forOffer?'هذا أساس تقديري للمقارنة. عند الاختيار تعتمد مبلغ عرض الكابتن. لا تُضاف رسوم انتظار تلقائية.':
              estimate.disclaimer || 'الأجرة تقديرية حتى تختار عرض الكابتن.'}
          </Body>
        </Stack>
 );
}
