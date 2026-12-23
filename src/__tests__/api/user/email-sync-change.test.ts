/**
 * The email-change confirmations must be sent with the member's real id.
 * An empty userId made every email_logs insert fail (invalid uuid), so a failed
 * send left no record and was never retried by the email cron.
 */

import { NextRequest } from 'next/server'

const USER_ID = '11111111-1111-4111-8111-111111111111'
const OLD_EMAIL = 'old@example.com'
const NEW_EMAIL = 'new@example.com'
const SUPPORT_EMAIL = 'support@example.com'

const mockSendEmailImmediately = jest.fn()
jest.mock('@/lib/email/service', () => ({
  emailService: {
    sendEmailImmediately: (...args: unknown[]) => mockSendEmailImmediately(...args),
  },
  EMAIL_EVENTS: { EMAIL_CHANGE_CONFIRMED: 'email_change_confirmed' },
}))

jest.mock('@/lib/xero/contacts', () => ({
  syncEmailChangeToXero: jest.fn().mockResolvedValue({ success: true }),
}))

jest.mock('@/lib/logging/logger', () => ({
  logger: { logSystem: jest.fn() },
}))

jest.mock('@/lib/supabase/server', () => ({
  createClient: jest.fn(async () => ({
    auth: {
      getUser: async () => ({
        data: { user: { id: USER_ID, email: NEW_EMAIL } },
        error: null,
      }),
      getUserIdentities: async () => ({ data: { identities: [] } }),
    },
    from: () => ({
      select: () => ({
        eq: () => ({
          single: async () => ({
            data: { id: USER_ID, email: OLD_EMAIL, first_name: 'Pat' },
            error: null,
          }),
        }),
      }),
    }),
  })),
  createAdminClient: jest.fn(() => ({
    from: () => ({
      update: () => ({ eq: async () => ({ error: null }) }),
      insert: async () => ({ error: null }),
    }),
  })),
}))

import { POST } from '@/app/api/user/email/sync-change/route'

describe('POST /api/user/email/sync-change', () => {
  const originalEnv = process.env

  beforeEach(() => {
    jest.clearAllMocks()
    process.env = {
      ...originalEnv,
      LOOPS_EMAIL_CHANGE_CONFIRMED_TEMPLATE_ID: 'tmpl-email-change',
      SUPPORT_EMAIL,
    }
    mockSendEmailImmediately.mockResolvedValue({ success: true })
  })

  afterAll(() => {
    process.env = originalEnv
  })

  it("sends all three confirmations with the member's id", async () => {
    const response = await POST(
      new NextRequest('http://localhost/api/user/email/sync-change', {
        method: 'POST',
        body: JSON.stringify({ oldEmail: OLD_EMAIL, newEmail: NEW_EMAIL }),
      })
    )

    expect(response.status).toBe(200)
    const sends = mockSendEmailImmediately.mock.calls.map(([options]) => ({
      userId: options.userId,
      email: options.email,
    }))
    expect(sends).toEqual([
      { userId: USER_ID, email: OLD_EMAIL },
      { userId: USER_ID, email: NEW_EMAIL },
      { userId: USER_ID, email: SUPPORT_EMAIL },
    ])
  })
})
