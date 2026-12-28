import {isEmbeddedAppearancePreview} from '@bthwani/ui/shared/appearance-preview';
import {OperatorExperience} from './features/appearance/OperatorExperience';

import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { HashRouter } from 'react-router';
import { App } from './app/App';
import {OperatorAccountRecovery,isOperatorRecoveryPage} from './features/auth/AccountRecovery';
import { OperatorThemeProvider } from './ui/OperatorThemeProvider';


const container = document.getElementById('root');
if (!container) throw new Error('Missing root element');

createRoot(container).render(
  <StrictMode>
    <OperatorThemeProvider>
      <HashRouter>
        {isOperatorRecoveryPage()?<OperatorAccountRecovery/>:isEmbeddedAppearancePreview()?<OperatorExperience/>:<App />}
      </HashRouter>
    </OperatorThemeProvider>
  </StrictMode>,
);
