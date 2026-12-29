import {StoreDeliveryThresholdPanel} from '../delivery/StoreDeliveryThresholdPanel';
import { StorePublicationConsentPanel } from '../publication/StorePublicationConsentPanel';
import { StorePreparationEstimatePanel } from '../preparation/StorePreparationEstimatePanel';
import { StoreBusinessContactPanel } from '../contact/StoreBusinessContactPanel';
import {StoreDiscoveryLocationPanel} from '../locations/StoreDiscoveryLocationPanel';
import type { ReactNode } from 'react';
import { View } from 'react-native';
import type {
  ActiveServiceArea,
  DraftProfile,
  Session,
  SetStoreAvailabilityInput,
  Store,
  StoreAvailability,
  StoreBranch,
  StoreBranchInput,
  productClient as merchantClient,
} from '@bthwani/api-client';
import { Body, Button, Stack, Title } from '@bthwani/ui/components';
import { StoreSettingsNavigation, type StoreSettingsSection } from '../../dashboard/StoreSettingsNavigation';
import { AvailabilityPanel } from '../availability/AvailabilityPanel';
import { BranchesPanel, type BranchSave } from '../locations/BranchesPanel';
import { StoreBusinessLinksPanel } from '../locations/StoreBusinessLinksPanel';
import { DraftEditor } from './DraftEditor';
import { StoreAppearanceEditor } from '../appearance/StoreAppearanceEditor';
import { StoreMediaEditor } from '../appearance/StoreMediaEditor';
import { StoreInfoPagesEditor } from './StoreInfoPagesEditor';
import { StoreReelsPanel } from '../appearance/StoreReelsPanel';

type MerchantClient = ReturnType<typeof merchantClient>;

function SectionContent({ active, children }: { active: boolean; children: ReactNode }) {
  return (
    <View
      style={{ display: active ? 'flex' : 'none' }}
      accessibilityElementsHidden={!active}
      importantForAccessibility={active ? 'auto' : 'no-hide-descendants'}
    >
      {children}
    </View>
  );
}

type Props = {
  client: MerchantClient | null;
  session: Session | null;
  store: Store;
  settingsSection: StoreSettingsSection;
  onChangeSection: (section: StoreSettingsSection) => void;
  profile: DraftProfile | null;
  availability: StoreAvailability | null;
  availabilityVerified: boolean;
  availabilityBlocked: boolean;
  availabilityRecovery: ReactNode;
  activeServiceAreas: ActiveServiceArea[] | null;
  busy: boolean;
  onProfileChange: (next: DraftProfile) => void;
  onSaveProfile: (input: DraftProfile) => Promise<boolean>;
  onReloadAreas: () => void;
  onSaveAvailability: (input: SetStoreAvailabilityInput) => Promise<void>;
  onReadBranches: () => Promise<StoreBranch[] | null>;
  onSaveBranch: (branchId: string, input: StoreBranchInput) => Promise<BranchSave>;
};

export function StoreSettingsPanel({
  client,
  session,
  store,
  settingsSection,
  onChangeSection,
  profile,
  availability,
  availabilityVerified,
  availabilityBlocked,
  availabilityRecovery,
  activeServiceAreas,
  busy,
  onProfileChange,
  onSaveProfile,
  onReloadAreas,
  onSaveAvailability,
  onReadBranches,
  onSaveBranch,
}: Props) {
  return (
    <Stack gap="lg">
      <Stack gap="xs">
        <Title>إعدادات المتجر</Title>
        <Body color="muted">إدارة بيانات المتجر واستقبال الطلبات ومواعيد العمل.</Body>
      </Stack>
      <StoreSettingsNavigation section={settingsSection} onChange={onChangeSection} />
      <SectionContent active={settingsSection === 'details'}>
        {profile ? (
          <Stack gap="lg">
            <DraftEditor key={`draft-${store.id}`} client={client} profile={profile} busy={busy} change={onProfileChange} save={onSaveProfile}
              openOptional={onChangeSection} contact={client && session && settingsSection === 'details' && profile.stage === 'draft' ?
                <StoreBusinessContactPanel key={`contact-${store.id}`} client={client} session={session} storeId={store.id}/> : null}/>
            {client && session && settingsSection === 'details' && profile.stage !== 'draft' ?
              <StoreBusinessContactPanel key={`contact-${store.id}`} client={client} session={session} storeId={store.id}/> : null}
            {client && session && settingsSection === 'details' ?
              <StorePreparationEstimatePanel key={`preparation-${store.id}`} client={client} session={session} storeId={store.id}/> : null}
            {client&&session&&profile.stage==='published'&&settingsSection==='details'?
              <StoreDiscoveryLocationPanel key={store.id} client={client} session={session} storeId={store.id} busy={busy}/>:null}
            {client&&session?(['marketplace','search'] as const).map(setting=><StorePublicationConsentPanel key={store.id+setting}
              client={client} session={session} storeId={store.id} setting={setting} active={settingsSection==='details'} busy={busy}/>):null}
          </Stack>
        ) : (
          <Body>لا توجد بيانات متجر متاحة.</Body>
        )}
      </SectionContent>
      {settingsSection === 'delivery' && client && session ? (
        <StoreDeliveryThresholdPanel key={store.id} client={client} session={session} storeId={store.id} blocked={busy}/>
      ) : null}
      <SectionContent
        active={
          settingsSection === 'operations' ||
          settingsSection === 'hours' ||
          settingsSection === 'delivery'
        }
      >
        {availabilityRecovery}
        {availability ? <SectionContent active={availabilityVerified}>
          <AvailabilityPanel
            key={store.id}
            client={client}
            session={session}
            storeId={store.id}
            section={
              settingsSection === 'hours' || settingsSection === 'delivery'
                ? settingsSection
                : 'operations'
            }
            availability={availability}
            activeServiceAreas={activeServiceAreas}
            busy={busy||availabilityBlocked}
            onRetryAreas={onReloadAreas}
            onSave={onSaveAvailability}
          />
        </SectionContent> : null}
      </SectionContent>
      <SectionContent active={settingsSection === 'appearance'}>
        {settingsSection === 'appearance' && client && session ? (
          <Stack gap="md">
            {profile?.stage === 'draft' ? <Button variant="secondary" onPress={() => onChangeSection('details')}>العودة لإعداد المتجر</Button> : null}
            <StoreAppearanceEditor key={store.id} client={client} session={session} id={store.id} name={store.name} />
            <StoreMediaEditor key={`media-${store.id}`} client={client} session={session} id={store.id} />
          </Stack>
        ) : null}
      </SectionContent>
      <SectionContent active={settingsSection === 'branches'}>
        {settingsSection==='branches' && client && session ? <StoreBusinessLinksPanel key={`business-${store.id}`} client={client} session={session} storeId={store.id}/> : null}
        {availability&&availabilityVerified ? (
          <BranchesPanel
            key={store.id}
            client={client}
            session={session}
            storeId={store.id}
            busy={busy}
            areas={activeServiceAreas}
            onRead={onReadBranches}
            onSave={onSaveBranch}
            onReloadAreas={onReloadAreas}
          />
        ) : (
          <Body>بيانات الفروع غير متاحة حاليًا.</Body>
        )}
      </SectionContent>
      <SectionContent active={settingsSection === 'pages'}>
        {settingsSection === 'pages' && client && session ? (
          <>
            {profile?.stage === 'draft' ? <Button variant="secondary" onPress={() => onChangeSection('details')}>العودة لإعداد المتجر</Button> : null}
            <StoreInfoPagesEditor client={client} session={session} storeId={store.id} busy={busy} />
            <StoreReelsPanel client={client} session={session} storeId={store.id} />
          </>
        ) : null}
      </SectionContent>
    </Stack>
  );
}
