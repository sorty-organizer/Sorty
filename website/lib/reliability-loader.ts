'use client'

type WebsiteReliabilityModule = typeof import('./reliability')

let reliabilityPromise: Promise<WebsiteReliabilityModule> | undefined

/** Loads and caches the async website reliability module on first use. */
export function loadWebsiteReliability(): Promise<WebsiteReliabilityModule> {
  reliabilityPromise ??= import('./reliability')
  return reliabilityPromise
}

/** Returns the cached reliability module promise without starting a download. */
export function getLoadedWebsiteReliability():
  | Promise<WebsiteReliabilityModule>
  | undefined {
  return reliabilityPromise
}
