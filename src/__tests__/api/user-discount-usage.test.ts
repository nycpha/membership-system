/**
 * @jest-environment node
 */
import { NextRequest } from 'next/server'

jest.mock('@/lib/supabase/server')
jest.mock('@/lib/logging/logger', () => ({
  logger: { logSystem: jest.fn() },
}))

type UsageQuery = {
  table: string
  filters: Array<[string, unknown]>
}

let currentUser: { id: string } | null
let isAdmin: boolean
let adminQueries: UsageQuery[]
let memberViewReads: number

function memberClient() {
  return {
    auth: { getUser: jest.fn(async () => ({ data: { user: currentUser }, error: null })) },
    from: jest.fn((table: string) => {
      if (table === 'discount_usage_computed') memberViewReads += 1
      return {
        select: jest.fn().mockReturnThis(),
        eq: jest.fn().mockReturnThis(),
        gte: jest.fn().mockReturnThis(),
        single: jest.fn(async () => ({ data: { is_admin: isAdmin }, error: null })),
      }
    }),
  }
}

function adminClient() {
  return {
    from: jest.fn((table: string) => {
      const query: UsageQuery = { table, filters: [] }
      adminQueries.push(query)
      type Builder = {
        select: jest.Mock
        eq: jest.Mock
        gte: jest.Mock
      }
      const builder: Builder = {
        select: jest.fn((): Builder => builder),
        eq: jest.fn((column: string, value: unknown): Builder => {
          query.filters.push([column, value])
          return builder
        }),
        gte: jest.fn(async () => ({
          data: [
            { amount_saved: 5000, season_name: 'Fall', season_end_date: '2099-01-01', discount_category_id: 'cat-1', discount_category_name: 'Scholarship' },
            { amount_saved: 2500, season_name: 'Fall', season_end_date: '2099-01-01', discount_category_id: 'cat-1', discount_category_name: 'Scholarship' },
          ],
          error: null,
        })),
      }
      return builder
    }),
  }
}

const server = jest.requireMock('@/lib/supabase/server')
server.createClient = jest.fn(async () => memberClient())
server.createAdminClient = jest.fn(() => adminClient())

import { GET } from '@/app/api/user-discount-usage/route'

function request(query = '') {
  return new NextRequest(`http://localhost/api/user-discount-usage${query}`)
}

beforeEach(() => {
  currentUser = { id: 'member-1' }
  isAdmin = false
  adminQueries = []
  memberViewReads = 0
})

describe('GET /api/user-discount-usage', () => {
  it('reads the view with the service role, scoped to the caller, so categories resolve', async () => {
    const res = await GET(request())
    const body = await res.json()

    expect(res.status).toBe(200)
    expect(memberViewReads).toBe(0)
    expect(adminQueries).toHaveLength(1)
    expect(adminQueries[0].table).toBe('discount_usage_computed')
    expect(adminQueries[0].filters).toEqual([['user_id', 'member-1']])
    expect(body.discountUsage).toEqual([
      {
        seasonName: 'Fall',
        categories: [{ categoryName: 'Scholarship', categoryId: 'cat-1', totalAmount: 7500 }],
        totalAmount: 7500,
      },
    ])
  })

  it('refuses a member asking for another user before reading anything', async () => {
    const res = await GET(request('?userId=someone-else'))

    expect(res.status).toBe(403)
    expect(adminQueries).toHaveLength(0)
  })

  it('lets an admin read another user', async () => {
    isAdmin = true
    const res = await GET(request('?userId=member-2'))

    expect(res.status).toBe(200)
    expect(adminQueries[0].filters).toEqual([['user_id', 'member-2']])
  })

  it('returns 401 without a session', async () => {
    currentUser = null
    const res = await GET(request())

    expect(res.status).toBe(401)
    expect(adminQueries).toHaveLength(0)
  })
})
