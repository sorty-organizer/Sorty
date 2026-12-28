import {
  initializeWebsiteAnalytics,
  isWebsiteAnalyticsEnabled,
} from './lib/analytics'
import { loadWebsiteReliability } from './lib/reliability-loader'

const initializeAnalyticsAfterInteraction = () => initializeWebsiteAnalytics()

window.addEventListener('pointerdown', initializeAnalyticsAfterInteraction, {
  once: true,
  passive: true,
})
window.addEventListener('keydown', initializeAnalyticsAfterInteraction, {
  once: true,
})
window.setTimeout(initializeWebsiteAnalytics, 10_000)

const initializeReliability = () => {
  if (!isWebsiteAnalyticsEnabled()) {
    return
  }

  void loadWebsiteReliability().then(({ initializeWebsiteReliability }) =>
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
    window.requestIdleCallback(initializeReliability, { timeout: 2_000 })
  } else {
    window.setTimeout(initializeReliability, 1_000)
  }
}

window.addEventListener('pointerdown', initializeReliabilityAfterInteraction, {
  once: true,
  passive: true,
})
window.addEventListener('keydown', initializeReliabilityAfterInteraction, {
  once: true,
})
