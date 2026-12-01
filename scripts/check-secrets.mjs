#!/usr/bin/env node
// Fails if anything that looks like a secret is tracked in the repo, or if
// the app code mentions an all-access database key.
//
// This is a first line of defence that runs anywhere with no install. The
// CI workflow also runs gitleaks, which knows many more secret formats.
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

const tracked = execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], {
  encoding: 'utf8',
})
  .split('\0')
  .filter(Boolean);

const SKIP = /^(package-lock\.json|assets\/|scripts\/check-secrets\.mjs$)|\.(png|jpg|jpeg|gif|webp|ico|icon|ttf|otf|woff2?)$/;

const SECRET_PATTERNS = [
  ['a Supabase secret key', /sb_secret_[A-Za-z0-9_-]{16,}/],
  ['a JSON web token', /eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/],
  ['a private key', /-----BEGIN [A-Z ]*PRIVATE KEY-----/],
  ['an Anthropic API key', /sk-ant-[A-Za-z0-9_-]{20,}/],
  ['a Stripe live key', /(sk|rk)_live_[A-Za-z0-9]{16,}/],
  ['a Postmark, Resend or Twilio style token assignment', /(POSTMARK|RESEND|TWILIO)[A-Z_]*\s*=\s*['"]?[A-Za-z0-9_-]{20,}/],
  ['a database URL with a password', /postgres(ql)?:\/\/[^\s:@/]+:[^\s@/]{6,}@(?!localhost|127\.0\.0\.1)/],
];

// Inside the app, nothing may refer to an all-access key at all. The one
// file allowed to name them is the check that refuses them.
const APP_FORBIDDEN = [/service_role/i, /SERVICE_ROLE/, /SUPABASE_SECRET/i];
const APP_ALLOWED = new Set(['src/lib/env.ts', 'src/lib/__tests__/env.test.ts']);

const problems = [];

for (const file of tracked) {
  if (SKIP.test(file)) continue;
  if (/(^|\/)\.env(\..*)?$/.test(file) && !file.endsWith('.env.example')) {
    problems.push(`${file}: environment files must not be committed`);
    continue;
  }
  let text;
  try {
    text = readFileSync(file, 'utf8');
  } catch {
    continue;
  }
  for (const [label, pattern] of SECRET_PATTERNS) {
    if (pattern.test(text)) problems.push(`${file}: looks like it contains ${label}`);
  }
  if (file.startsWith('src/') && !APP_ALLOWED.has(file)) {
    for (const pattern of APP_FORBIDDEN) {
      if (pattern.test(text)) problems.push(`${file}: app code must never refer to an all-access key (${pattern})`);
    }
  }
}

if (problems.length > 0) {
  console.error('Secret check failed:\n' + problems.map((p) => `  - ${p}`).join('\n'));
  process.exit(1);
}
console.log(`Secret check passed: ${tracked.length} files scanned.`);
