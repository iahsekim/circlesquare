import { useState } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { Button, ErrorText, Field } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { ageBand, parseBirthDate, toIsoDate, utcToday } from '@/features/age/age';
import { requestSignInCode, verifySignInCode } from '@/features/auth/email-code';
import { supabase } from '@/lib/supabase';

type Step =
  | { name: 'choose' }
  | { name: 'birth-date' }
  | { name: 'too-young' }
  | { name: 'email'; birthDate?: string }
  | { name: 'code'; sentTo: string };

export default function SignInScreen() {
  const [step, setStep] = useState<Step>({ name: 'choose' });
  const [birthInput, setBirthInput] = useState('');
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  function go(next: Step) {
    setError(null);
    setStep(next);
  }

  // The age question comes before the email question, so nothing personal
  // is collected from a child under 13.
  function checkBirthDate() {
    const today = utcToday();
    const parsed = parseBirthDate(birthInput, today);
    if (!parsed.ok) {
      setError(parsed.message);
      return;
    }
    if (ageBand(parsed.value, today) === 'under_13') {
      setBirthInput('');
      go({ name: 'too-young' });
      return;
    }
    go({ name: 'email', birthDate: toIsoDate(parsed.value) });
  }

  async function sendCode(birthDate: string | undefined) {
    setBusy(true);
    setError(null);
    const result = await requestSignInCode(supabase, email, birthDate);
    setBusy(false);
    if (result.ok) {
      setCode('');
      setStep({ name: 'code', sentTo: result.value });
    } else {
      setError(result.message);
    }
  }

  async function checkCode(sentTo: string) {
    setBusy(true);
    setError(null);
    const result = await verifySignInCode(supabase, sentTo, code);
    setBusy(false);
    // On success the session listener in the root layout swaps the screen.
    if (!result.ok) setError(result.message);
  }

  return (
    <ThemedView style={styles.fill}>
      <SafeAreaView style={styles.fill}>
        <KeyboardAvoidingView style={styles.fill} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
          <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
            <ThemedText type="subtitle" accessibilityRole="header">
              CircleSquare
            </ThemedText>

            {step.name === 'choose' && (
              <>
                <ThemedText themeColor="textSecondary">Your team, in one place.</ThemedText>
                <Button label="Sign in" onPress={() => go({ name: 'email' })} />
                <Button label="Create an account" onPress={() => go({ name: 'birth-date' })} quiet />
              </>
            )}

            {step.name === 'birth-date' && (
              <>
                <ThemedText themeColor="textSecondary">First, what is your date of birth?</ThemedText>
                <Field
                  label="Date of birth (MM/DD/YYYY)"
                  value={birthInput}
                  onChangeText={setBirthInput}
                  placeholder="04/09/2010"
                  keyboardType="numbers-and-punctuation"
                  autoComplete="birthdate-full"
                  returnKeyType="next"
                  onSubmitEditing={checkBirthDate}
                />
                <ErrorText message={error} />
                <Button label="Continue" onPress={checkBirthDate} />
                <Button label="Back" onPress={() => go({ name: 'choose' })} quiet />
              </>
            )}

            {step.name === 'too-young' && (
              <>
                <ThemedText>CircleSquare is for people 13 and older.</ThemedText>
                <ThemedText themeColor="textSecondary">
                  Ask a parent or your coach how your team shares information with younger athletes.
                </ThemedText>
              </>
            )}

            {step.name === 'email' && (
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
                  onSubmitEditing={() => sendCode(step.birthDate)}
                />
                <ErrorText message={error} />
                <Button label="Send me a code" onPress={() => sendCode(step.birthDate)} busy={busy} />
                <Button label="Back" onPress={() => go({ name: 'choose' })} quiet />
              </>
            )}

            {step.name === 'code' && (
              <>
                <ThemedText themeColor="textSecondary">We sent a code to {step.sentTo}. Enter it below.</ThemedText>
                <Field
                  label="Sign-in code"
                  value={code}
                  onChangeText={setCode}
                  autoComplete="one-time-code"
                  inputMode="numeric"
                  returnKeyType="done"
                  onSubmitEditing={() => checkCode(step.sentTo)}
                />
                <ErrorText message={error} />
                <Button label="Sign in" onPress={() => checkCode(step.sentTo)} busy={busy} />
                <Button label="Use a different email" onPress={() => go({ name: 'choose' })} quiet />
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
