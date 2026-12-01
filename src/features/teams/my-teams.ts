import type { SupabaseClient } from '@supabase/supabase-js';
import { z } from 'zod';

import { fail, ok, type Result } from '@/lib/result';

const teamSchema = z.object({
  id: z.uuid(),
  org_id: z.uuid(),
  name: z.string(),
  sport: z.string(),
});

export type Team = { id: string; orgId: string; name: string; sport: string };

type QueryClient = Pick<SupabaseClient, 'from'>;

/**
 * The teams the signed-in person can see. Row-level security decides which
 * rows come back; this only hides teams that have been retired.
 */
export async function listMyTeams(client: QueryClient): Promise<Result<Team[]>> {
  const { data, error } = await client
    .from('teams')
    .select('id, org_id, name, sport')
    .is('deleted_at', null)
    .order('name');
  if (error) return fail('We could not load your teams. Pull down to try again.');

  const parsed = z.array(teamSchema).safeParse(data);
  if (!parsed.success) return fail('We could not load your teams. Pull down to try again.');

  return ok(parsed.data.map((row) => ({ id: row.id, orgId: row.org_id, name: row.name, sport: row.sport })));
}
