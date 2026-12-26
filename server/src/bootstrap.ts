import type { IDatabaseAdapter } from './contracts/database.ts';
import { UserRepository } from './repositories/user_repository.ts';

/**
 * Ensures the 5 role-based realistic Egyptian accounts exist with secure
 * PBKDF2-SHA256 salted password hashes after D1 migrations have been applied.
 * Note: Initial demo credentials are created ONLY if the users table does not
 * yet contain those phone numbers, and can be rotated via password update or SQL.
 */
export async function ensureDemoAccountsSeeded(
  db: IDatabaseAdapter,
  seedPasscodePrefix: string = 'Golden',
): Promise<void> {
  const users = new UserRepository(db);
  const existingOwner = await users.findByPhone('01000000001');
  if (existingOwner) return;

  await users.ensureSeedUser({
    id: 'usr_owner_1',
    name: 'أحمد المنشاوي',
    phone: '01000000001',
    password: `${seedPasscodePrefix}@Owner1`,
    role: 'owner',
    branchId: null,
  });

  await users.ensureSeedUser({
    id: 'usr_branch_nasr',
    name: 'مصطفى عبد الرحمن',
    phone: '01000000002',
    password: `${seedPasscodePrefix}@Branch1`,
    role: 'branch_staff',
    branchId: 'br_nasr',
  });

  await users.ensureSeedUser({
    id: 'usr_branch_helio',
    name: 'كريم الشافعي',
    phone: '01000000003',
    password: `${seedPasscodePrefix}@Branch2`,
    role: 'branch_staff',
    branchId: 'br_helio',
  });

  await users.ensureSeedUser({
    id: 'usr_courier_1',
    name: 'محمود سعيد',
    phone: '01000000004',
    password: `${seedPasscodePrefix}@Courier1`,
    role: 'courier',
    branchId: null,
    lat: 30.0641,
    lng: 31.3369,
  });

  await users.ensureSeedUser({
    id: 'usr_customer_1',
    name: 'محمد السيد',
    phone: '01000000005',
    password: `${seedPasscodePrefix}@Customer1`,
    role: 'customer',
    branchId: null,
  });
}
