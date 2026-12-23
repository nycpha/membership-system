import { useSyncExternalStore } from 'react'

const subscribe = () => () => {}

/**
 * False on the server and during hydration, true afterwards (and from the first render on
 * client-side navigation). Gate browser-only values (WebAuthn support, sessionStorage) on it so
 * the hydrated markup matches the server's, without copying them into state from an effect.
 */
export function useHydrated(): boolean {
  return useSyncExternalStore(subscribe, () => true, () => false)
}
