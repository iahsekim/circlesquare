import { useRouter } from 'expo-router';
import { useState } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet } from 'react-native';

import { Button, ErrorText, Field } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { acceptInvite, previewInvite, type InvitePreview } from '@/features/invites/team-invite';
import { roleLabel } from '@/features/teams/roles';
import { supabase } from '@/lib/supabase';

export default function JoinTeamScreen() {
  const router = useRouter();
  const [code, setCode] = useState('');
  const [preview, setPreview] = useState<InvitePreview | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function check() {
    setBusy(true);
    setError(null);
    const result = await previewInvite(supabase, code);
    setBusy(false);
    if (result.ok) {
      setPreview(result.value);
    } else {
      setError(result.message);
    }
  }

  async function join() {
    setBusy(true);
    setError(null);
    const result = await acceptInvite(supabase, code);
    setBusy(false);
    if (result.ok) {
      router.back();
    } else {
      setError(result.message);
    }
  }

  return (
    <ThemedView style={styles.fill}>
      <KeyboardAvoidingView style={styles.fill} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          {preview === null ? (
            <>
              <ThemedText themeColor="textSecondary">Enter the code your coach gave you.</ThemedText>
              <Field
                label="Team code"
                value={code}
                onChangeText={setCode}
                autoCapitalize="characters"
                autoCorrect={false}
                returnKeyType="go"
                onSubmitEditing={check}
              />
              <ErrorText message={error} />
              <Button label="Find my team" onPress={check} busy={busy} />
            </>
          ) : (
            <>
              <ThemedText type="subtitle" accessibilityRole="header">
                {preview.teamName}
              </ThemedText>
              <ThemedText themeColor="textSecondary">
                {preview.orgName} · {preview.sport}
              </ThemedText>
              <ThemedText>You will join as: {roleLabel(preview.role)}</ThemedText>
              <ErrorText message={error} />
              <Button label="Join this team" onPress={join} busy={busy} />
              <Button label="Use a different code" onPress={() => setPreview(null)} quiet />
            </>
          )}
        </ScrollView>
      </KeyboardAvoidingView>
    </ThemedView>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  content: {
    gap: Spacing.three,
    padding: Spacing.four,
    width: '100%',
    maxWidth: MaxContentWidth,
    alignSelf: 'center',
  },
});
