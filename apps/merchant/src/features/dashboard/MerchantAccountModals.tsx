import { Modal, ScrollView, View } from 'react-native';
import type { Session, productClient as merchantClient } from '@bthwani/api-client';
import { Body, Button, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import { PasswordPanel } from '@bthwani/ui-expo/delivery-board';
import { ForegroundAlertSettings } from '@bthwani/ui-expo/foreground-alerts';
import { PushDeviceSettings } from '@bthwani/ui-expo/push-devices';
import { useDesignTheme } from '@bthwani/ui-expo/theme';
import { DeviceAppearanceSettings } from '@bthwani/ui-expo/device-appearance';
import { PersonalAppearanceEditor } from '../appearance/PersonalAppearanceEditor';

type MerchantClient = ReturnType<typeof merchantClient>;

type Props = {
  logoutPending: boolean;
  client: MerchantClient | null;
  session: Session | null;
  personalOpen: boolean;
  personalSaving: boolean;
  onClosePersonal: () => void;
  onPersonalBusyChange: (busy: boolean) => void;
  securityOpen: boolean;
  onCloseSecurity: () => void;
  pendingSwitch: number | null;
  onConfirmSwitch: (target: number) => void;
  onCancelSwitch: () => void;
};

export function MerchantAccountModals({
  logoutPending,
  client,
  session,
  personalOpen,
  personalSaving,
  onClosePersonal,
  onPersonalBusyChange,
  securityOpen,
  onCloseSecurity,
  pendingSwitch,
  onConfirmSwitch,
  onCancelSwitch,
}: Props) {
  const theme = useDesignTheme();
  return (
    <>
      {!logoutPending && client && session && personalOpen ? (
        <Modal
          visible
          transparent
          animationType="fade"
          onRequestClose={() => {
            if (!personalSaving) onClosePersonal();
          }}
        >
          <View style={{ flex: 1, justifyContent: 'center', alignItems: 'center', padding: 16, backgroundColor: theme.overlay }}>
            <ScrollView style={{ width: '100%', maxWidth: 560, maxHeight: '90%' }} contentContainerStyle={{ padding: 16 }}>
              <Stack background="surface" radius="card" padding="lg" gap="md">
                <Button compact variant="ghost" disabled={personalSaving} onPress={onClosePersonal}>
                  إغلاق مظهر التطبيق
                </Button>
                <DeviceAppearanceSettings />
                <PersonalAppearanceEditor client={client} session={session} onBusyChange={onPersonalBusyChange} />
              </Stack>
            </ScrollView>
          </View>
        </Modal>
      ) : null}
      {!logoutPending && client && session ? (
        <Modal visible={securityOpen} transparent animationType="fade" onRequestClose={onCloseSecurity}>
          <View style={{ flex: 1, justifyContent: 'center', alignItems: 'center', padding: 16, backgroundColor: theme.overlay }}>
            <ScrollView style={{ width: '100%', maxWidth: 560, maxHeight: '90%' }} contentContainerStyle={{ padding: 16 }}>
              <Stack background="surface" radius="card" padding="lg" gap="md">
                <Button compact variant="ghost" onPress={onCloseSecurity}>
                  إغلاق
                </Button>
                <PushDeviceSettings appRole="merchant" client={client} session={session} />
                <ForegroundAlertSettings appRole="merchant" />
                <PasswordPanel key={client.context(session)} client={client} session={session} />
              </Stack>
            </ScrollView>
          </View>
        </Modal>
      ) : null}
      <Modal visible={pendingSwitch !== null} transparent animationType="fade" onRequestClose={onCancelSwitch}>
        <View style={{ flex: 1, justifyContent: 'center', alignItems: 'center', padding: 16, backgroundColor: theme.overlay }}>
          <Stack background="surface" radius="card" padding="lg" gap="md" width="100%" maxWidth={420}>
            <SectionTitle>تعديلات غير محفوظة</SectionTitle>
            <Body>احفظ تعديلات المتجر قبل التبديل أو أكد تجاهلها.</Body>
            <Button
              variant="danger"
              onPress={() => {
                if (pendingSwitch !== null) onConfirmSwitch(pendingSwitch);
              }}
            >
              تجاهل التعديلات والمتابعة
            </Button>
            <Button variant="ghost" onPress={onCancelSwitch}>
              إلغاء
            </Button>
          </Stack>
        </View>
      </Modal>
    </>
  );
}
