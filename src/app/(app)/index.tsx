import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, RefreshControl, StyleSheet, View } from 'react-native';

import { Button, ErrorText } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { listMyTeams, type Team } from '@/features/teams/my-teams';
import { supabase } from '@/lib/supabase';

export default function MyTeamsScreen() {
  const router = useRouter();
  const [teams, setTeams] = useState<Team[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [refreshing, setRefreshing] = useState(false);

  const load = useCallback(async () => {
    const result = await listMyTeams(supabase);
    if (result.ok) {
      setTeams(result.value);
      setError(null);
    } else {
      setError(result.message);
    }
  }, []);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  async function refresh() {
    setRefreshing(true);
    await load();
    setRefreshing(false);
  }

  return (
    <ThemedView style={styles.fill}>
      <FlatList
        data={teams ?? []}
        keyExtractor={(team) => team.id}
        contentContainerStyle={styles.content}
        refreshControl={<RefreshControl refreshing={refreshing} onRefresh={refresh} />}
        ListHeaderComponent={<ErrorText message={error} />}
        ListEmptyComponent={
          teams === null ? undefined : (
            <ThemedText themeColor="textSecondary">
              You are not on a team yet. Create one, or ask your coach for the team link.
            </ThemedText>
          )
        }
        renderItem={({ item }) => (
          <ThemedView type="backgroundElement" style={styles.card}>
            <ThemedText type="smallBold">{item.name}</ThemedText>
            <ThemedText type="small" themeColor="textSecondary">
              {item.sport}
            </ThemedText>
          </ThemedView>
        )}
        ListFooterComponent={
          <View style={styles.actions}>
            <Button label="Join a team with a code" onPress={() => router.push('/join')} />
            <Button label="Create a team" onPress={() => router.push('/create-team')} quiet />
            <Button label="Sign out" onPress={() => supabase.auth.signOut()} quiet />
          </View>
        }
      />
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
  card: { borderRadius: 12, padding: Spacing.three, gap: Spacing.one },
  actions: { gap: Spacing.three, marginTop: Spacing.three },
});
