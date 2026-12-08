/**
 * @jest-environment node
 */
import { NextRequest } from 'next/server'

jest.mock('@/lib/supabase/server')
jest.mock('@/lib/logging/logger', () => ({
  logger: { logSystem: jest.fn(), logPaymentProcessing: jest.fn() },
}))
jest.mock('@/lib/services/waitlist-payment-service', () => ({
  WaitlistPaymentService: { chargeWaitlistUser: jest.fn() },
}))
jest.mock('@/lib/services/registration-validation-service', () => ({
  RegistrationValidationService: {
    canUserRegister: jest.fn(),
    validateMembershipRequirementAsync: jest.fn(),
  },
}))
jest.mock('@/lib/email/captain-notifications', () => ({ stageCaptainRosterChangeNotification: jest.fn() }))
jest.mock('@/lib/email/admin-notifications', () => ({ stageAdminNewRegistrationNotification: jest.fn() }))
jest.mock('@/lib/email/waitlist-notifications', () => ({ stageWaitlistSelectedEmail: jest.fn() }))
jest.mock('@/lib/run-after-response', () => ({ runAfterResponse: jest.fn() }))

const waitlistEntry = {
  id: 'wl-1',
  user_id: 'member-2',
  registration_id: 'reg-1',
  registration_category_id: 'cat-1',
  discount_code_id: null,
  use_payment_plan: false,
  removed_at: null,
  users: { id: 'member-2', first_name: 'Oli', last_name: 'Other', email: 'o@example.test' },
  registrations: { id: 'reg-1', name: 'Team', season_id: 's-1', required_membership_id: null, seasons: null },
  registration_categories: { id: 'cat-1', custom_name: 'Skater', price: 10000, required_membership_id: null, categories: null },
}

function chain(result: unknown) {
  const builder: Record<string, jest.Mock> = {}
  for (const method of ['select', 'eq', 'is']) builder[method] = jest.fn(() => builder)
  builder.single = jest.fn(async () => result)
  builder.maybeSingle = jest.fn(async () => result)
  return builder
}

const captainClient = {
  label: 'captain',
  auth: { getUser: jest.fn(async () => ({ data: { user: { id: 'captain-1' } } })) },
  from: jest.fn((table: string) => {
    if (table === 'users') return chain({ data: { is_admin: false }, error: null })
    if (table === 'registration_captains') return chain({ data: { id: 'cap-1' }, error: null })
    throw new Error(`unexpected captain-client read of ${table}`)
  }),
}

const adminClient = {
  label: 'admin',
  from: jest.fn((table: string) => {
    if (table === 'waitlists') return chain({ data: waitlistEntry, error: null })
    throw new Error(`unexpected admin read of ${table}`)
  }),
}

const server = jest.requireMock('@/lib/supabase/server')
server.createClient = jest.fn(async () => captainClient)
server.createAdminClient = jest.fn(() => adminClient)

import { POST } from '@/app/api/waitlists/[waitlistId]/select/route'
import { RegistrationValidationService } from '@/lib/services/registration-validation-service'
import { WaitlistPaymentService } from '@/lib/services/waitlist-payment-service'

describe('POST /api/waitlists/[waitlistId]/select duplicate-registration guard', () => {
  it("checks the waitlisted member's registrations with the service role, so a captain is told they are already registered", async () => {
    const canUserRegister = RegistrationValidationService.canUserRegister as jest.Mock
    canUserRegister.mockResolvedValue({ canRegister: false, error: 'User is already registered for this event' })

    const res = await POST(
      new NextRequest('http://localhost/api/waitlists/wl-1/select', { method: 'POST', body: '{}' }),
      { params: Promise.resolve({ waitlistId: 'wl-1' }) }
    )

    expect(canUserRegister).toHaveBeenCalledWith(adminClient, 'member-2', 'reg-1')
    expect(res.status).toBe(400)
    expect((await res.json()).error).toBe('User is already registered for this event')
    expect(WaitlistPaymentService.chargeWaitlistUser).not.toHaveBeenCalled()
  })
})
