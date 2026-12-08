/**
 * /auth/callback redirects to `next` after sign-in. It must only accept a
 * same-site path, never an absolute or protocol-relative URL (open redirect).
 */
import { createClient } from '@/lib/supabase/server'

jest.mock('@/lib/supabase/server', () => ({ createClient: jest.fn() }))
jest.mock('@/lib/logging/logger', () => ({ logger: { logSystem: jest.fn() } }))

async function redirectFor(next: string | null) {
  ;(createClient as jest.Mock).mockResolvedValue({
    auth: { exchangeCodeForSession: jest.fn().mockResolvedValue({ data: { user: { id: 'u1' } }, error: null }) }
  })
  const { GET } = await import('@/app/auth/callback/route')
  const url = new URL('https://my.example.org/auth/callback')
  url.searchParams.set('code', 'abc')
  if (next !== null) url.searchParams.set('next', next)
  const response = await GET(new Request(url, { headers: { 'x-forwarded-host': 'my.example.org' } }))
  return response.headers.get('location')
}

describe('GET /auth/callback - next parameter', () => {
  it('follows a same-site path', async () => {
    expect(await redirectFor('/user/registrations')).toBe('https://my.example.org/user/registrations')
  })

  it('defaults to /dashboard', async () => {
    expect(await redirectFor(null)).toBe('https://my.example.org/dashboard')
  })

  it.each(['//evil.example.com', '/\\evil.example.com', 'https://evil.example.com', '@evil.example.com', 'evil'])(
    'ignores %s',
    async (next) => {
      expect(await redirectFor(next)).toBe('https://my.example.org/dashboard')
    }
  )
})
