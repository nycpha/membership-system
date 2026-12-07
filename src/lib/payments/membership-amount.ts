/**
 * Server-side check that the amount a client asks to be charged for a membership
 * reconciles with the membership's price. The client computes the amount for
 * display, but the server must never charge (or grant for free) anything that
 * does not match: price, price minus a stated assistance amount, or price plus a
 * stated donation.
 */

export const MEMBERSHIP_DURATIONS = [3, 6, 12] as const
const MONTHLY_ONLY_DURATIONS = new Set<number>([3, 6])

export type MembershipAmountInput = {
  priceMonthly: number
  priceAnnual: number
  allowMonthly: boolean | null
  durationMonths: unknown
  amountToCharge: unknown
  paymentOption: unknown
  assistanceAmount: unknown
  donationAmount: unknown
}

export type MembershipAmountResult =
  | { ok: true; membershipAmount: number; expectedAmount: number }
  | { ok: false; error: string }

const isCents = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v)
const isPresent = (v: unknown) => v !== undefined && v !== null && v !== 0

export function validateMembershipAmount(input: MembershipAmountInput): MembershipAmountResult {
  const { priceMonthly, priceAnnual, allowMonthly, durationMonths, amountToCharge, paymentOption, assistanceAmount, donationAmount } = input

  if (typeof durationMonths !== 'number' || !(MEMBERSHIP_DURATIONS as readonly number[]).includes(durationMonths)) {
    return { ok: false, error: 'Invalid membership duration' }
  }
  if (MONTHLY_ONLY_DURATIONS.has(durationMonths) && allowMonthly === false) {
    return { ok: false, error: 'This membership is only available annually' }
  }
  if (!isCents(amountToCharge) || amountToCharge < 0) {
    return { ok: false, error: 'Invalid amount' }
  }

  const membershipAmount = Math.round(durationMonths === 12 ? priceAnnual : priceMonthly * durationMonths)
  const option = paymentOption ?? 'standard'
  let expectedAmount: number

  switch (option) {
    case 'standard':
      if (isPresent(assistanceAmount) || isPresent(donationAmount)) {
        return { ok: false, error: 'Assistance or donation amounts require the matching payment option' }
      }
      expectedAmount = membershipAmount
      break
    case 'assistance':
      if (!isCents(assistanceAmount) || assistanceAmount < 0 || Math.round(assistanceAmount) > membershipAmount) {
        return { ok: false, error: 'Invalid assistance amount' }
      }
      if (isPresent(donationAmount)) {
        return { ok: false, error: 'A donation cannot be combined with assistance' }
      }
      expectedAmount = membershipAmount - Math.round(assistanceAmount)
      break
    case 'donation': {
      // An empty donation field reaches the server as null (NaN in JSON); treat it as no donation.
      const donation = donationAmount === undefined || donationAmount === null ? 0 : donationAmount
      if (!isCents(donation) || donation < 0) {
        return { ok: false, error: 'Invalid donation amount' }
      }
      if (isPresent(assistanceAmount)) {
        return { ok: false, error: 'Assistance cannot be combined with a donation' }
      }
      expectedAmount = membershipAmount + Math.round(donation)
      break
    }
    default:
      return { ok: false, error: 'Invalid payment option' }
  }

  if (Math.round(amountToCharge) !== expectedAmount) {
    return { ok: false, error: 'Amount does not match the membership price' }
  }

  return { ok: true, membershipAmount, expectedAmount }
}
