"""HTTP qualification helpers for a fully returned merchant-funded coupon order."""

CODE = "RETURN100"
SUBTOTAL = 500
DISCOUNT = 100
NET = 400
MERCHANT = 384
PLATFORM = 16


def create_coupon(call, base_url, store_id, merchant_headers, check):
    path = f"/stores/{store_id}/coupons"
    status, coupon = call(base_url, path, "POST", {
        "code": CODE, "title": "خصم المرتجع التجريبي", "discountType": "fixed_minor",
        "discountValue": DISCOUNT, "currency": "YER", "minSubtotalMinor": 0, "active": True,
    }, merchant_headers)
    check("Merchant creates the captured refund coupon",
          status == 201 and coupon["code"] == CODE and coupon["fundingSource"] == "merchant")
    return coupon


def order_with_coupon(request):
    return {**request, "couponCode": CODE}


def check_order(order, check):
    coupon = order.get("appliedCoupon") or {}
    check("Checkout records the exact merchant coupon and net total",
          coupon.get("code") == CODE and coupon.get("fundingSource") == "merchant"
          and coupon.get("subtotalMinor") == SUBTOTAL and coupon.get("discountMinor") == DISCOUNT
          and coupon.get("finalTotalMinor") == NET and order["totalMinor"] == NET)


def check_refund(preview, check):
    check("Full refund uses the captured net and original settlement shares",
          preview["status"] == "eligible" and preview["currency"] == "YER"
          and preview["amountMinor"] == preview["walletMinor"] == NET and preview["cashMinor"] == 0
          and preview["merchantMinor"] == MERCHANT and preview["platformMinor"] == PLATFORM)
