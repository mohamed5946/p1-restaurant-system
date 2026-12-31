import type { IDatabaseAdapter } from './contracts/database.ts';
import { UserRepository } from './repositories/user_repository.ts';

/**
 * Strictly opt-in test fixture seeder (NEVER called in production).
 * Production deployments disable `allowDemoSeed` so zero demo accounts are ever created or re-seeded.
 */
export async function ensureTestAccountsSeeded(
  db: IDatabaseAdapter,
  seedPasscodePrefix: string = 'QadoraTest',
): Promise<void> {
  const users = new UserRepository(db);
  const existingOwner = await users.findByPhone('01000000001');
  if (existingOwner) return;

  await users.ensureSeedUser({
    id: 'usr_owner_1',
    name: 'إدارة قدورة',
    phone: '01000000001',
    password: `${seedPasscodePrefix}@Owner1`,
    role: 'owner',
    branchId: null,
    verifiedUntil: 4_102_444_800_000,
  });
}
