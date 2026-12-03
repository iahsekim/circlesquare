import { Stack } from 'expo-router';

import { AgeGate } from '@/components/age-gate';

export default function AppLayout() {
  return (
    <AgeGate>
      <Stack>
        <Stack.Screen name="index" options={{ title: 'My teams' }} />
        <Stack.Screen name="create-team" options={{ title: 'New team', presentation: 'modal' }} />
        <Stack.Screen name="join" options={{ title: 'Join a team', presentation: 'modal' }} />
      </Stack>
    </AgeGate>
  );
}
