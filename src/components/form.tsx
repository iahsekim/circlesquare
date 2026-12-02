import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  TextInput,
  View,
  type TextInputProps,
} from 'react-native';

import { ThemedText } from '@/components/themed-text';
import { Spacing } from '@/constants/theme';
import { useTheme } from '@/hooks/use-theme';

type FieldProps = TextInputProps & { label: string };

/** A labelled text field. The label is announced by screen readers. */
export function Field({ label, style, ...inputProps }: FieldProps) {
  const theme = useTheme();
  return (
    <View style={styles.field}>
      <ThemedText type="smallBold">{label}</ThemedText>
      <TextInput
        accessibilityLabel={label}
        placeholderTextColor={theme.textSecondary}
        style={[
          styles.input,
          { color: theme.text, backgroundColor: theme.backgroundElement, borderColor: theme.backgroundSelected },
          style,
        ]}
        {...inputProps}
      />
    </View>
  );
}

type ButtonProps = {
  label: string;
  onPress: () => void;
  busy?: boolean;
  disabled?: boolean;
  quiet?: boolean;
};

export function Button({ label, onPress, busy = false, disabled = false, quiet = false }: ButtonProps) {
  const theme = useTheme();
  const blocked = busy || disabled;
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={{ disabled: blocked, busy }}
      disabled={blocked}
      onPress={onPress}
      style={({ pressed }) => [
        styles.button,
        { backgroundColor: quiet ? theme.backgroundElement : theme.text, opacity: blocked ? 0.5 : pressed ? 0.8 : 1 },
      ]}>
      {busy ? (
        <ActivityIndicator color={quiet ? theme.text : theme.background} />
      ) : (
        <ThemedText type="smallBold" style={{ color: quiet ? theme.text : theme.background }}>
          {label}
        </ThemedText>
      )}
    </Pressable>
  );
}

/** A problem to fix. Announced as soon as it appears. */
export function ErrorText({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <ThemedText accessibilityRole="alert" accessibilityLiveRegion="polite" type="small" style={styles.error}>
      {message}
    </ThemedText>
  );
}

const styles = StyleSheet.create({
  field: { gap: Spacing.two },
  input: {
    minHeight: 48,
    borderRadius: 12,
    borderWidth: 1,
    paddingHorizontal: Spacing.three,
    fontSize: 16,
  },
  button: {
    minHeight: 48,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: Spacing.four,
  },
  error: { color: '#C62828' },
});
