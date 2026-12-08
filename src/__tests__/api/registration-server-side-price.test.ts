/**
 * The registration payment route must price a registration from
 * registration_categories.price, not from the amount the browser sends. A
 * request with `amount: 0` for a priced category used to go straight to the
 * free path and mark the registration paid.
 */
import { NextRequest } from 'next/server'
import { createClient, createAdminClient } from '@/lib/supabase/server'
import { RegistrationValidationService } from '@/lib/services/registration-validation-service'

jest.mock('@/lib/supabase/server', () => ({
  createClient: jest.fn(),
  createAdminClient: jest.fn()
}))
jest.mock('@/lib/sentry-helpers', () => ({
  setPaymentContext: jest.fn(),
  capturePaymentError: jest.fn(),
  capturePaymentSuccess: jest.fn()
}))
jest.mock('@/lib/logging/logger', () => ({
  logger: { logPaymentProcessing: jest.fn(), logSystem: jest.fn() }
}))
jest.mock('@/lib/email', () => ({ emailService: {} }))
jest.mock('@/lib/payment-completion-processor', () => ({ paymentProcessor: {} }))
jest.mock('@/lib/registration-holds', () => ({
  releaseStaleProcessingHolds: jest.fn().mockResolvedValue({ released: 0, needsReconciliation: 0, stillHeld: 0, errors: [] })
}))
jest.mock('@/lib/services/registration-validation-service', () => ({
  RegistrationValidationService: {
    // Sentinel: the paid path's first eligibility check. Reaching it proves the
    // request did not take the free path.
    canUserRegister: jest.fn().mockResolvedValue({ canRegister: false, error: 'PAID_PATH_REACHED' }),
    validateMembershipRequirementAsync: jest.fn().mockResolvedValue({ hasRequiredMembership: true }),
    validateGoalieRequirement: jest.fn().mockReturnValue({ eligible: true })
  }
}))

function registrationLookup(price: number) {
  return {
    select: jest.fn().mockReturnValue({
      eq: jest.fn().mockReturnValue({
        single: jest.fn().mockResolvedValue({
          data: {
            id: 'reg-1',
            name: 'Chelsea Challenge',
            required_membership_id: null,
            season: { end_date: '2027-02-28' },
            registration_categories: [
              { id: 'cat-1', price, required_membership_id: null, category: { name: 'Skater', is_goalie_only: false } }
            ]
          },
          error: null
        })
      })
    })
  }
}

async function post(body: Record<string, unknown>, from: jest.Mock) {
  ;(createClient as jest.Mock).mockResolvedValue({
    auth: { getUser: jest.fn().mockResolvedValue({ data: { user: { id: 'user-1', email: 'u@example.com' } }, error: null }) },
    from
  })
  ;(createAdminClient as jest.Mock).mockReturnValue({
    from: jest.fn().mockReturnValue({ insert: jest.fn().mockResolvedValue({ error: null }) })
  })
  const { POST } = await import('@/app/api/create-registration-payment-intent/route')
  return POST(new NextRequest('http://localhost/api/create-registration-payment-intent', {
    method: 'POST',
    body: JSON.stringify({ registrationId: 'reg-1', categoryId: 'cat-1', policiesAccepted: true, ...body })
  }))
}

describe('POST /api/create-registration-payment-intent - server-side price', () => {
  beforeEach(() => jest.clearAllMocks())

  it('does not treat amount: 0 as free when the category has a price', async () => {
    const from = jest.fn().mockReturnValueOnce(registrationLookup(65000))
    const response = await post({ amount: 0 }, from)

    expect(await response.json()).toEqual({ error: 'PAID_PATH_REACHED' })
    expect(response.status).toBe(400)
    expect(RegistrationValidationService.canUserRegister).toHaveBeenCalled()
    // The free handler would have looked the registration up a second time.
    expect(from).toHaveBeenCalledTimes(1)
  })

  it('does not trust an underpriced client amount either', async () => {
    const from = jest.fn().mockReturnValueOnce(registrationLookup(65000))
    const response = await post({ amount: 1 }, from)

    expect(await response.json()).toEqual({ error: 'PAID_PATH_REACHED' })
    expect(from).toHaveBeenCalledTimes(1)
  })

  it('no longer requires the client to send an amount', async () => {
    const from = jest.fn().mockReturnValueOnce(registrationLookup(65000))
    const response = await post({}, from)

    expect(await response.json()).toEqual({ error: 'PAID_PATH_REACHED' })
  })

  it('takes the free path for a $0 category whatever amount the client sends', async () => {
    // The free handler re-reads the registration; make that second read fail so
    // the test stops at a response distinguishable from the paid path's.
    const from = jest.fn()
      .mockReturnValueOnce(registrationLookup(0))
      .mockReturnValueOnce({
        select: jest.fn().mockReturnValue({
          eq: jest.fn().mockReturnValue({
            single: jest.fn().mockResolvedValue({ data: null, error: { message: 'stop' } })
          })
        })
      })
    const response = await post({ amount: 5000 }, from)

    expect(response.status).toBe(404)
    expect(await response.json()).toEqual({ error: 'Registration not found' })
    expect(RegistrationValidationService.canUserRegister).not.toHaveBeenCalled()
  })
})
