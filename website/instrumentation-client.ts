import {
  initializeWebsiteAnalytics,
  isWebsiteAnalyticsEnabled,
} from './lib/analytics'

const initializeAnalyticsAfterInteraction = () => initializeWebsiteAnalytics()

window.addEventListener('pointerdown', initializeAnalyticsAfterInteraction, {
  once: true,
  passive: true,
})
window.addEventListener('keydown', initializeAnalyticsAfterInteraction, {
  once: true,
})
window.setTimeout(initializeWebsiteAnalytics, 10_000)

let reliabilityModule: Promise<typeof import('./lib/reliability')> | undefined

const loadWebsiteReliability = () => {
  if (!isWebsiteAnalyticsEnabled()) {
    return
  }

  reliabilityModule ??= import('./lib/reliability')
  void reliabilityModule.then(({ initializeWebsiteReliability }) =>
    initializeWebsiteReliability(),
  )
}

const initializeReliabilityAfterInteraction = () => {
  window.removeEventListener('pointerdown', initializeReliabilityAfterInteraction)
  window.removeEventListener('keydown', initializeReliabilityAfterInteraction)

  if (!isWebsiteAnalyticsEnabled()) {
    return
  }

  if (typeof window.requestIdleCallback === 'function') {
    window.requestIdleCallback(loadWebsiteReliability, { timeout: 2_000 })
  } else {
    window.setTimeout(loadWebsiteReliability, 1_000)
  }
}

window.addEventListener('pointerdown', initializeReliabilityAfterInteraction, {
  once: true,
  passive: true,
})
window.addEventListener('keydown', initializeReliabilityAfterInteraction, {
  once: true,
})
