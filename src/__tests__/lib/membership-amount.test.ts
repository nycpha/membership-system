import { validateMembershipAmount, MembershipAmountInput } from '@/lib/payments/membership-amount'

const base: MembershipAmountInput = {
  priceMonthly: 1000,
  priceAnnual: 10000,
  allowMonthly: true,
  durationMonths: 12,
  amountToCharge: 10000,
  paymentOption: 'standard',
  assistanceAmount: undefined,
  donationAmount: undefined,
}

const check = (overrides: Partial<MembershipAmountInput>) => validateMembershipAmount({ ...base, ...overrides })

describe('validateMembershipAmount', () => {
  it('accepts the annual and monthly prices for a standard purchase', () => {
    expect(check({})).toEqual({ ok: true, membershipAmount: 10000, expectedAmount: 10000 })
    expect(check({ durationMonths: 6, amountToCharge: 6000 }).ok).toBe(true)
    expect(check({ paymentOption: undefined }).ok).toBe(true)
  })

  it('rejects a standard purchase that charges less than the price, including $0', () => {
    expect(check({ amountToCharge: 0 })).toEqual({ ok: false, error: 'Amount does not match the membership price' })
    expect(check({ amountToCharge: 1 }).ok).toBe(false)
    expect(check({ amountToCharge: 9999 }).ok).toBe(false)
  })

  it('rejects assistance or donation amounts on a standard purchase', () => {
    expect(check({ assistanceAmount: 10000, amountToCharge: 0 }).ok).toBe(false)
    expect(check({ donationAmount: 500, amountToCharge: 10500 }).ok).toBe(false)
  })

  it('accepts assistance that reconciles with the price, including full assistance', () => {
    expect(check({ paymentOption: 'assistance', assistanceAmount: 4000, amountToCharge: 6000 }).ok).toBe(true)
    expect(check({ paymentOption: 'assistance', assistanceAmount: 10000, amountToCharge: 0 }).ok).toBe(true)
  })

  it('accepts a half-cent assistance input, as the client sends it (price 10000, input "25.005")', () => {
    expect(check({ paymentOption: 'assistance', assistanceAmount: 7499.5, amountToCharge: 2500.5 }).ok).toBe(true)
    expect(check({ paymentOption: 'assistance', assistanceAmount: 9999.5, amountToCharge: 0.5 }).ok).toBe(true)
  })

  it('rejects assistance that does not reconcile, is negative, or exceeds the price', () => {
    expect(check({ paymentOption: 'assistance', assistanceAmount: 4000, amountToCharge: 0 }).ok).toBe(false)
    expect(check({ paymentOption: 'assistance', assistanceAmount: -500, amountToCharge: 10500 }).ok).toBe(false)
    expect(check({ paymentOption: 'assistance', assistanceAmount: 20000, amountToCharge: 0 }).ok).toBe(false)
    expect(check({ paymentOption: 'assistance', assistanceAmount: undefined, amountToCharge: 0 }).ok).toBe(false)
  })

  it('accepts a donation on top of the price, and an empty donation field as no donation', () => {
    expect(check({ paymentOption: 'donation', donationAmount: 2500, amountToCharge: 12500 }).ok).toBe(true)
    expect(check({ paymentOption: 'donation', donationAmount: null, amountToCharge: 10000 }).ok).toBe(true)
    // parseFloat('10.10') * 100 is not an exact integer
    expect(check({ paymentOption: 'donation', donationAmount: 10.1 * 100, amountToCharge: 11010 }).ok).toBe(true)
  })

  it('rejects a donation purchase that charges less than price plus donation', () => {
    expect(check({ paymentOption: 'donation', donationAmount: 2500, amountToCharge: 2500 }).ok).toBe(false)
    expect(check({ paymentOption: 'donation', donationAmount: -5000, amountToCharge: 5000 }).ok).toBe(false)
  })

  it('rejects unknown durations, monthly durations on annual-only memberships, and unknown options', () => {
    expect(check({ durationMonths: 1, amountToCharge: 1000 }).ok).toBe(false)
    expect(check({ durationMonths: 0, amountToCharge: 0 }).ok).toBe(false)
    expect(check({ durationMonths: 3, amountToCharge: 3000, allowMonthly: false }).ok).toBe(false)
    expect(check({ paymentOption: 'free' }).ok).toBe(false)
  })

  it('rejects a missing or negative amount', () => {
    expect(check({ amountToCharge: undefined }).ok).toBe(false)
    expect(check({ amountToCharge: -1 }).ok).toBe(false)
  })
})
