import { colors } from '@bthwani/design-tokens';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { ConfigProvider } from 'antd';
import arEG from 'antd/locale/ar_EG';
import { App } from './app/App';

const container = document.getElementById('root');
if (!container) {
  throw new Error('Missing root element');
}

document.body.style.backgroundColor = colors.surfaceOperator;

createRoot(container).render(
  <StrictMode>
    <ConfigProvider
      direction="rtl"
      locale={arEG}
      theme={{
        token: {
          colorPrimary: colors.actionPrimary,
          borderRadius: 10,
        },
      }}
    >
      <App />
    </ConfigProvider>
  </StrictMode>,
);
