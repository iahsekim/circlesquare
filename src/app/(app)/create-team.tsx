import { useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, View } from 'react-native';

import { Button, ErrorText, Field } from '@/components/form';
import { ThemedText } from '@/components/themed-text';
import { ThemedView } from '@/components/themed-view';
import { MaxContentWidth, Spacing } from '@/constants/theme';
import { useSession } from '@/features/auth/session';
import {
  createOrgWithTeam,
  createTeamInOrg,
  listMyAdminOrgs,
  ORG_KINDS,
  type AdminOrg,
  type OrgKind,
} from '@/features/orgs/create-org';
import { useTheme } from '@/hooks/use-theme';
import { supabase } from '@/lib/supabase';

const KIND_LABELS: Record<OrgKind, string> = {
  school: 'High school',
  college: 'College',
  club: 'Club',
  independent: 'Other',
};

export default function CreateTeamScreen() {
  const router = useRouter();
  const theme = useTheme();
  const { session } = useSession();
  const userId = session?.user.id;
  // Schools and clubs this person already runs. null = a new one.
  const [myOrgs, setMyOrgs] = useState<AdminOrg[]>([]);
  const [orgId, setOrgId] = useState<string | null>(null);
  const [orgName, setOrgName] = useState('');
  const [orgKind, setOrgKind] = useState<OrgKind>('school');
  const [teamName, setTeamName] = useState('');
  const [sport, setSport] = useState('Wrestling');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (userId === undefined) return;
    let active = true;
    listMyAdminOrgs(supabase, userId).then((result) => {
      if (!active || !result.ok) return;
      setMyOrgs(result.value);
      // Default to the school or club they already have.
      setOrgId(result.value[0]?.id ?? null);
    });
    return () => {
      active = false;
    };
  }, [userId]);

  async function submit() {
    setBusy(true);
    setError(null);
    const result =
      orgId === null
        ? await createOrgWithTeam(supabase, { orgName, orgKind, teamName, sport })
        : await createTeamInOrg(supabase, { orgId, teamName, sport });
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
          <ThemedText themeColor="textSecondary">
            The team belongs to the school or club, not to the coach. You will be its first admin and head
            coach.
          </ThemedText>
          {myOrgs.length > 0 && (
            <View style={styles.group} accessibilityRole="radiogroup" accessibilityLabel="School or club">
              <ThemedText type="smallBold">School or club</ThemedText>
              <View style={styles.choices}>
                {[...myOrgs, { id: null, name: 'A new school or club' }].map((org) => {
                  const selected = org.id === orgId;
                  return (
                    <Pressable
                      key={org.id ?? 'new'}
                      accessibilityRole="radio"
                      accessibilityState={{ selected }}
                      accessibilityLabel={org.name}
                      onPress={() => setOrgId(org.id)}
                      style={[styles.choice, { backgroundColor: selected ? theme.text : theme.backgroundElement }]}>
                      <ThemedText type="small" style={{ color: selected ? theme.background : theme.text }}>
                        {org.name}
                      </ThemedText>
                    </Pressable>
                  );
                })}
              </View>
            </View>
          )}
          {orgId === null && (
            <>
              <Field label="School or club name" value={orgName} onChangeText={setOrgName} autoCapitalize="words" />
              <View style={styles.group} accessibilityRole="radiogroup" accessibilityLabel="Kind of organization">
                <ThemedText type="smallBold">Kind of organization</ThemedText>
                <View style={styles.choices}>
                  {ORG_KINDS.map((kind) => {
                    const selected = kind === orgKind;
                    return (
                      <Pressable
                        key={kind}
                        accessibilityRole="radio"
                        accessibilityState={{ selected }}
                        accessibilityLabel={KIND_LABELS[kind]}
                        onPress={() => setOrgKind(kind)}
                        style={[styles.choice, { backgroundColor: selected ? theme.text : theme.backgroundElement }]}>
                        <ThemedText type="small" style={{ color: selected ? theme.background : theme.text }}>
                          {KIND_LABELS[kind]}
                        </ThemedText>
                      </Pressable>
                    );
                  })}
                </View>
              </View>
            </>
          )}
          <Field label="Team name" value={teamName} onChangeText={setTeamName} autoCapitalize="words" />
          <Field label="Sport" value={sport} onChangeText={setSport} autoCapitalize="words" />
          <ErrorText message={error} />
          <Button label="Create team" onPress={submit} busy={busy} />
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
  group: { gap: Spacing.two },
  choices: { flexDirection: 'row', flexWrap: 'wrap', gap: Spacing.two },
  choice: { minHeight: 44, borderRadius: 22, paddingHorizontal: Spacing.three, justifyContent: 'center' },
});
