import { useState } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { Button, ErrorText, Field } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { requestSignInCode, verifySignInCode } from '@/features/auth/email-code';
import { supabase } from '@/lib/supabase';

export default function SignInScreen() {
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function sendCode() {
    setBusy(true);
    setError(null);
    const result = await requestSignInCode(supabase, email);
    setBusy(false);
    if (result.ok) {
      setSentTo(result.value);
    } else {
      setError(result.message);
    }
  }

  async function checkCode() {
    if (sentTo === null) return;
    setBusy(true);
    setError(null);
    const result = await verifySignInCode(supabase, sentTo, code);
    setBusy(false);
    // On success the session listener in the root layout swaps the screen.
    if (!result.ok) setError(result.message);
  }

  function startOver() {
    setSentTo(null);
    setCode('');
    setError(null);
  }

  return (
    <ThemedView style={styles.fill}>
      <SafeAreaView style={styles.fill}>
        <KeyboardAvoidingView style={styles.fill} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
          <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
            <ThemedText type="subtitle" accessibilityRole="header">
              CircleSquare
            </ThemedText>
            {sentTo === null ? (
              <>
                <ThemedText themeColor="textSecondary">
                  Enter your email and we will send you a sign-in code. There is no password.
                </ThemedText>
                <Field
                  label="Email"
                  value={email}
                  onChangeText={setEmail}
                  autoCapitalize="none"
                  autoComplete="email"
                  autoCorrect={false}
                  inputMode="email"
                  returnKeyType="send"
                  onSubmitEditing={sendCode}
                />
                <ErrorText message={error} />
                <Button label="Send me a code" onPress={sendCode} busy={busy} />
              </>
            ) : (
              <>
                <ThemedText themeColor="textSecondary">We sent a code to {sentTo}. Enter it below.</ThemedText>
                <Field
                  label="Sign-in code"
                  value={code}
                  onChangeText={setCode}
                  autoComplete="one-time-code"
                  inputMode="numeric"
                  returnKeyType="done"
                  onSubmitEditing={checkCode}
                />
                <ErrorText message={error} />
                <Button label="Sign in" onPress={checkCode} busy={busy} />
                <Button label="Use a different email" onPress={startOver} quiet />
              </>
            )}
          </ScrollView>
        </KeyboardAvoidingView>
      </SafeAreaView>
    </ThemedView>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  content: {
    flexGrow: 1,
    justifyContent: 'center',
    gap: Spacing.three,
    padding: Spacing.four,
    width: '100%',
    maxWidth: MaxContentWidth,
    alignSelf: 'center',
  },
});
