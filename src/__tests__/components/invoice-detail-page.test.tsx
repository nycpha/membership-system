import { renderToStaticMarkup } from 'react-dom/server'
import type { ReactElement } from 'react'
import InvoiceDetailPage from '@/app/(user)/user/invoices/[id]/page'
import { getActiveTenant, getAuthenticatedXeroClient } from '@/lib/xero/client'
import { getOrCreateXeroContact } from '@/lib/xero/contacts'
import { logger } from '@/lib/logging/logger'

// Like the real redirect(): it works by throwing
jest.mock('next/navigation', () => ({
  redirect: jest.fn((url: string) => {
    throw new Error(`NEXT_REDIRECT:${url}`)
  }),
}))
jest.mock('@/lib/supabase/server', () => ({
  createClient: jest.fn(async () => ({
    auth: { getUser: async () => ({ data: { user: { id: 'user-1' } } }) },
  })),
}))
jest.mock('@/lib/xero/client', () => ({ getActiveTenant: jest.fn(), getAuthenticatedXeroClient: jest.fn() }))
jest.mock('@/lib/xero/contacts', () => ({ getOrCreateXeroContact: jest.fn() }))
jest.mock('@/lib/logging/logger', () => ({ logger: { logXeroSync: jest.fn() } }))

const getInvoice = jest.fn()

const renderPage = () => InvoiceDetailPage({ params: Promise.resolve({ id: 'inv-1' }) })
const loggedOperations = () => (logger.logXeroSync as jest.Mock).mock.calls.map(call => call[0])

beforeEach(() => {
  jest.clearAllMocks()
  ;(getActiveTenant as jest.Mock).mockResolvedValue({ tenant_id: 'tenant-1' })
  ;(getAuthenticatedXeroClient as jest.Mock).mockResolvedValue({
    accountingApi: { getInvoice, getOnlineInvoice: jest.fn().mockResolvedValue({ body: {} }) },
  })
  ;(getOrCreateXeroContact as jest.Mock).mockResolvedValue({ success: true, xeroContactId: 'contact-1' })
  getInvoice.mockResolvedValue({
    body: {
      invoices: [{
        invoiceID: 'inv-1',
        invoiceNumber: 'INV-0042',
        status: 'PAID',
        total: 50,
        amountDue: 0,
        amountPaid: 50,
        date: '2026-01-15',
        contact: { contactID: 'contact-1' },
      }],
    },
  })
})

describe('/user/invoices/[id]', () => {
  it('renders an invoice that belongs to the user', async () => {
    const html = renderToStaticMarkup((await renderPage()) as ReactElement)
    expect(html).toContain('INV-0042')
    expect(html).toContain('$50.00')
  })

  // redirect() used to be called inside the page's own try/catch, which logged it as an error (#573)
  it.each([
    ['there is no Xero tenant', 'no-xero-tenant', () => (getActiveTenant as jest.Mock).mockResolvedValue(null)],
    ['the invoice does not exist', 'invoice-not-found', () => getInvoice.mockResolvedValue({ body: { invoices: [] } })],
    ['the invoice is another member\'s', 'invoice-access-denied', () =>
      (getOrCreateXeroContact as jest.Mock).mockResolvedValue({ success: true, xeroContactId: 'contact-2' })],
  ])('redirects without logging a false error when %s', async (_name, operation, arrange) => {
    arrange()
    await expect(renderPage()).rejects.toThrow('NEXT_REDIRECT:/user/invoices')
    expect(loggedOperations()).toContain(operation)
    expect(loggedOperations()).not.toContain('invoice-detail-error')
  })

  it('still logs a real failure before redirecting', async () => {
    getInvoice.mockRejectedValue(new Error('Xero is down'))
    await expect(renderPage()).rejects.toThrow('NEXT_REDIRECT:/user/invoices')
    expect(loggedOperations()).toContain('invoice-detail-error')
  })
})
