import { z } from 'zod';

/**
 * The two public settings the app needs to reach Supabase.
 *
 * Both are safe to ship inside the app: row-level security is what protects
 * the data. The all-access keys are NOT safe to ship, so this module refuses
 * to start if one is supplied by mistake.
 */
const envSchema = z.object({
  supabaseUrl: z.url({ protocol: /^https?$/ }),
  supabasePublishableKey: z
    .string()
    .min(20, 'The Supabase publishable key is missing or too short.')
    .refine((key) => !isAllAccessKey(key), {
      message:
        'An all-access Supabase key was supplied to the app. Only the publishable (anon) key may be used here.',
    }),
});

export type AppEnv = z.infer<typeof envSchema>;

export type RawEnv = {
  supabaseUrl: string | undefined;
  supabasePublishableKey: string | undefined;
};

export function parseEnv(raw: RawEnv): AppEnv {
  const result = envSchema.safeParse(raw);
  if (!result.success) {
    const problems = result.error.issues.map((issue) => issue.message).join(' ');
    throw new Error(`CircleSquare is not configured correctly. ${problems}`);
  }
  return result.data;
}

/** True for a Supabase secret key or a legacy service-role token. */
export function isAllAccessKey(key: string): boolean {
  if (key.startsWith('sb_secret_')) return true;
  const parts = key.split('.');
  const [, middle, last] = parts;
  if (middle === undefined || last === undefined || parts.length !== 3) return false;
  const payload = decodeBase64Url(middle);
  if (payload === null) return false;
  try {
    const claims: unknown = JSON.parse(payload);
    return (
      typeof claims === 'object' &&
      claims !== null &&
      'role' in claims &&
      (claims as { role: unknown }).role === 'service_role'
    );
  } catch {
    return false;
  }
}

const BASE64_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function decodeBase64Url(input: string): string | null {
  const normalized = input.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
  let bits = 0;
  let bitCount = 0;
  let output = '';
  for (const char of normalized) {
    const value = BASE64_ALPHABET.indexOf(char);
    if (value === -1) return null;
    bits = (bits << 6) | value;
    bitCount += 6;
    if (bitCount >= 8) {
      bitCount -= 8;
      output += String.fromCharCode((bits >> bitCount) & 0xff);
    }
  }
  return output;
}
