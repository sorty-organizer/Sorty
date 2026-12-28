'use client'

import {
  createContext,
  useContext,
  useEffect,
  useId,
  useRef,
  useState,
} from 'react'
import { ShieldCheck, X } from 'lucide-react'
import { usePathname } from 'next/navigation'
import {
  applyWebsiteAnalyticsPreference,
  isWebsiteAnalyticsEnabled,
  trackPageView,
  trackPrivacyPolicyClicked,
  trackRouteClicked,
  trackScrollDepth,
  trackSectionView,
  trackSponsorClicked,
  trackWebInteraction,
  WEBSITE_ANALYTICS_PREFERENCE_KEY,
  type WebsiteAnalyticsPreference,
} from '@/lib/analytics'
import {
  getLoadedWebsiteReliability,
  loadWebsiteReliability,
} from '@/lib/reliability-loader'

type AnalyticsPreferencesContextValue = {
  openPreferences: () => void
}

const AnalyticsPreferencesContext =
  createContext<AnalyticsPreferencesContextValue | null>(null)

function hideFooterLinksPopover() {
  const popover = document.getElementById('footer-links')
  if (popover instanceof HTMLElement && popover.matches(':popover-open')) {
    popover.hidePopover()
  }
}

export function AnalyticsProvider({ children }: { children: React.ReactNode }) {
  const pathname = usePathname()
  const dialog = useRef<HTMLDialogElement>(null)
  const [isEnabled, setIsEnabled] = useState(false)
  const [preference, setPreference] =
    useState<WebsiteAnalyticsPreference | null>(() => {
      if (typeof window === 'undefined') {
        return null
      }
      const stored = window.localStorage.getItem(
        WEBSITE_ANALYTICS_PREFERENCE_KEY,
      )
      return stored === 'allowed' || stored === 'denied' ? stored : null
    })
  const titleId = useId()
  const descriptionId = useId()

  useEffect(() => {
    trackPageView(pathname)

    const seen = new Set<string>()
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (!entry.isIntersecting || entry.intersectionRatio < 0.35) {
            continue
          }

          const element = entry.target as HTMLElement
          const section =
            element.dataset.analyticsSection || element.getAttribute('id')
          if (!section || seen.has(section)) {
            continue
          }

          seen.add(section)
          trackSectionView(section, pathname)
          observer.unobserve(element)
        }
      },
      { threshold: [0.35] },
    )

    const elements = document.querySelectorAll<HTMLElement>(
      'section[id], [data-analytics-section]',
    )
    elements.forEach((element) => observer.observe(element))
    return () => observer.disconnect()
  }, [pathname])

  useEffect(() => {
    const reached = new Set<number>()
    const thresholds = [25, 50, 75, 90, 100]
    let frame: number | null = null
    let resizeObserver: ResizeObserver | undefined

    const measureScrollDepth = () => {
      const scrollableHeight =
        document.documentElement.scrollHeight - window.innerHeight
      const depthPercent =
        scrollableHeight <= 0
          ? 100
          : Math.min(
              100,
              Math.round((window.scrollY / scrollableHeight) * 100),
            )

      for (const threshold of thresholds) {
        if (depthPercent < threshold || reached.has(threshold)) {
          continue
        }

        reached.add(threshold)
        trackScrollDepth(pathname, threshold)
      }

      if (reached.size === thresholds.length) {
        stopTracking()
      }
    }

    const handleScroll = () => {
      if (frame === null) {
        frame = window.requestAnimationFrame(() => {
          frame = null
          measureScrollDepth()
        })
      }
    }

    function stopTracking() {
      document.removeEventListener('scroll', handleScroll)
      window.removeEventListener('resize', handleScroll)
      if (resizeObserver) {
        resizeObserver.disconnect()
        resizeObserver = undefined
      }
      if (frame !== null) {
        window.cancelAnimationFrame(frame)
        frame = null
      }
    }

    measureScrollDepth()
    if (reached.size < thresholds.length) {
      document.addEventListener('scroll', handleScroll, { passive: true })
      window.addEventListener('resize', handleScroll, { passive: true })
      if (typeof ResizeObserver === 'function') {
        resizeObserver = new ResizeObserver(handleScroll)
        resizeObserver.observe(document.documentElement)
      }
    }
    return stopTracking
  }, [pathname])

  useEffect(() => {
    const handleClick = (event: MouseEvent) => {
      const target = event.target
      if (!(target instanceof Element)) {
        return
      }

      const anchor = target.closest<HTMLAnchorElement>('a[href]')
      if (anchor) {
        const destination = new URL(anchor.href, window.location.origin)
        if (destination.origin === window.location.origin) {
          trackRouteClicked(destination.pathname)
        }
      }

      if (target.closest('#footer-links a[href]')) {
        hideFooterLinksPopover()
      }

      const trackedElement = target.closest<HTMLElement>(
        '[data-analytics-action]',
      )
      if (!trackedElement) {
        return
      }

      const action = trackedElement.dataset.analyticsAction ?? 'clicked'
      const location =
        trackedElement.dataset.analyticsLocation ?? 'unknown'
      const analyticsTarget = trackedElement.dataset.analyticsTarget

      trackWebInteraction({
        action,
        component: trackedElement.dataset.analyticsComponent ?? 'control',
        location,
        target: analyticsTarget,
      })

      if (
        action === 'support_opened' &&
        analyticsTarget === 'github_sponsors'
      ) {
        trackSponsorClicked(location)
      }
      if (
        ['navigation_opened', 'footer_link_opened'].includes(action) &&
        ['privacy', 'privacy_policy'].includes(
          analyticsTarget?.toLowerCase().replace(/[^a-z0-9_:-]+/g, '_') ?? '',
        )
      ) {
        trackPrivacyPolicyClicked(location)
      }
    }

    document.addEventListener('click', handleClick)
    return () => document.removeEventListener('click', handleClick)
  }, [])

  function setAnalyticsPreference(next: WebsiteAnalyticsPreference) {
    window.localStorage.setItem(WEBSITE_ANALYTICS_PREFERENCE_KEY, next)
    applyWebsiteAnalyticsPreference(next)
    if (next === 'denied') {
      const loaded = getLoadedWebsiteReliability()
      if (loaded) {
        void loaded.then(({ applyWebsiteReliabilityPreference }) =>
          applyWebsiteReliabilityPreference('denied'),
        )
      }
    } else {
      void loadWebsiteReliability().then(
        ({ applyWebsiteReliabilityPreference }) =>
          applyWebsiteReliabilityPreference(next),
      )
    }
    setPreference(next)
    dialog.current?.close()

    if (next === 'allowed') {
      trackWebInteraction({
        action: 'analytics_allowed',
        component: 'analytics_preferences',
        location: 'footer',
        outcome: 'enabled',
      })
    }
  }

  function openAnalyticsPreferences() {
    hideFooterLinksPopover()
    const enabled = isWebsiteAnalyticsEnabled()
    setIsEnabled(enabled)
    dialog.current?.showModal()
    trackWebInteraction({
      action: 'analytics_preferences_opened',
      component: 'analytics_preferences',
      location: 'footer',
      outcome: enabled ? 'enabled' : 'disabled',
    })
  }

  function dismissAnalyticsPreferences(target: 'backdrop' | 'escape_key' | 'close_button') {
    dialog.current?.close()
    trackWebInteraction({
      action: 'analytics_preferences_dismissed',
      component: 'analytics_preferences',
      location: 'footer',
      target,
    })
  }

  return (
    <AnalyticsPreferencesContext.Provider
      value={{ openPreferences: openAnalyticsPreferences }}
    >
      {children}
      <dialog
        ref={dialog}
        aria-labelledby={titleId}
        aria-describedby={descriptionId}
        className="privacy-notice"
        onClose={() => document.querySelector<HTMLButtonElement>('[popovertarget="footer-links"]')?.focus({ preventScroll: true })}
        onCancel={event => {
          event.preventDefault()
          dismissAnalyticsPreferences('escape_key')
        }}
        onClick={event => {
          if (event.target === event.currentTarget) dismissAnalyticsPreferences('backdrop')
        }}
      >
        <section>
          <button type="button" className="panel-close" aria-label="Close preferences" onClick={() => dismissAnalyticsPreferences('close_button')}>
            <X size={19} />
          </button>
          <ShieldCheck size={48} className="mb-5" aria-hidden />
          <h2 id={titleId}>Website analytics</h2>
          <p id={descriptionId}>
            Sorty measures page visits, scrolling, button clicks, and technical errors. We don’t use tracking cookies, user profiles, or session replays. We don’t collect form text, files, or full referral URLs.
          </p>
          <p className="text-sm">
            Current setting: <strong>{isEnabled ? 'Allowed' : 'Not allowed'}</strong>
            {isEnabled && preference === null ? ' (default)' : ''}
          </p>
          <div className="privacy-actions">
            <button type="button" onClick={() => setAnalyticsPreference('denied')} className="panel-action">Don’t allow</button>
            <button type="button" onClick={() => setAnalyticsPreference('allowed')} className="panel-action">Allow analytics</button>
          </div>
        </section>
      </dialog>
    </AnalyticsPreferencesContext.Provider>
  )
}

export function AnalyticsPreferencesButton({
  className,
}: {
  className?: string
}) {
  const context = useContext(AnalyticsPreferencesContext)
  if (!context) {
    return null
  }

  return (
    <button
      type="button"
      onClick={context.openPreferences}
      className={className}
    >
      Analytics preferences
    </button>
  )
}
