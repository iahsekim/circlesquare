import { Stack } from 'expo-router';

export default function AppLayout() {
  return (
    <Stack>
      <Stack.Screen name="index" options={{ title: 'My teams' }} />
      <Stack.Screen name="create-team" options={{ title: 'New team', presentation: 'modal' }} />
    </Stack>
  );
}
