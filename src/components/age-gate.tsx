import { useEffect, useState, type PropsWithChildren } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { Button, ErrorText, Field } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { fetchMyAgeStatus, parseBirthDate, setMyAge, utcToday, type AgeStatus } from '@/features/age/age';
import { supabase } from '@/lib/supabase';

/**
 * Stands between sign-in and the rest of the app. The app opens only for
 * people the database knows to be 13 or older. An account with no age yet
 * is asked for a date of birth once.
 */
export function AgeGate({ children }: PropsWithChildren) {
  const [status, setStatus] = useState<AgeStatus | null>(null);
  const [birthInput, setBirthInput] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Bumped by "Try again" to ask the database once more.
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    fetchMyAgeStatus(supabase).then((result) => {
      if (!active) return;
      if (result.ok) {
        setStatus(result.value);
        setError(null);
      } else {
        setError(result.message);
      }
    });
    return () => {
      active = false;
    };
  }, [attempt]);

  function retry() {
    setError(null);
    setAttempt((count) => count + 1);
  }

  async function save() {
    const parsed = parseBirthDate(birthInput, utcToday());
    if (!parsed.ok) {
      setError(parsed.message);
      return;
    }
    setBusy(true);
    setError(null);
    const result = await setMyAge(supabase, parsed.value);
    setBusy(false);
    if (result.ok) {
      setStatus(result.value);
    } else {
      setError(result.message);
    }
  }

  if (status === 'minor' || status === 'adult') return <>{children}</>;

  return (
    <ThemedView style={styles.fill}>
      <SafeAreaView style={styles.fill}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          {status === null && error === null && <ActivityIndicator accessibilityLabel="Loading your account" />}

          {status === null && error !== null && (
            <>
              <ErrorText message={error} />
              <Button label="Try again" onPress={retry} />
            </>
          )}

          {status === 'unknown' && (
            <>
              <ThemedText type="subtitle" accessibilityRole="header">
                One more thing
              </ThemedText>
              <ThemedText themeColor="textSecondary">
                What is your date of birth? You only need to tell us once, and it cannot be changed here
                afterwards.
              </ThemedText>
              <Field
                label="Date of birth (MM/DD/YYYY)"
                value={birthInput}
                onChangeText={setBirthInput}
                placeholder="04/09/1985"
                keyboardType="numbers-and-punctuation"
                autoComplete="birthdate-full"
                returnKeyType="done"
                onSubmitEditing={save}
              />
              <ErrorText message={error} />
              <Button label="Continue" onPress={save} busy={busy} />
            </>
          )}

          {status === 'under_13' && (
            <>
              <ThemedText>CircleSquare is for people 13 and older.</ThemedText>
              <ThemedText themeColor="textSecondary">
                This account cannot be used. Ask a parent or your coach how your team shares information with
                younger athletes.
              </ThemedText>
            </>
          )}

          <Button label="Sign out" onPress={() => supabase.auth.signOut()} quiet />
        </ScrollView>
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
