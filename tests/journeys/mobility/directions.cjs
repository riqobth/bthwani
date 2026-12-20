const assert = require('node:assert/strict');

async function verifyDirections(page, card, label, address) {
  const context = page.context();
  let external;
  const intercept = async route => {
    external = route.request().url();
    await route.fulfill({ contentType: 'text/plain', body: 'Synthetic map' });
  };
  await context.route('https://www.google.com/maps/**', intercept);
  try {
    const button = card.getByRole('button', { name: label, exact: true });
    await button.click();
    await card.getByRole('button', { name: 'إلغاء', exact: true }).click();
    assert.equal(external, undefined);
    await button.click();
    const opened = context.waitForEvent('page');
    await card.getByRole('button', { name: 'مشاركة العنوان وفتح الخرائط', exact: true }).click();
    const popup = await opened;
    await popup.waitForLoadState();
    assert.ok(external);
    assert.equal(new URL(external).searchParams.get('destination'), address);
    await popup.close();
  } finally {
    await context.unroute('https://www.google.com/maps/**', intercept);
  }
}

module.exports = { verifyDirections };
