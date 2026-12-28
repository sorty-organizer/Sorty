'use client'

import { useSyncExternalStore } from 'react'
import { Glass } from '@samasante/liquid-glass'
import styles from './desktop.module.css'

const REDUCED_QUERY = '(prefers-reduced-transparency: reduce), (prefers-contrast: more)'

type GlassMode = 'fallback' | 'glass' | 'none'

function subscribeGlassMode(onChange: () => void) {
  const media = window.matchMedia(REDUCED_QUERY)
  media.addEventListener('change', onChange)
  return () => media.removeEventListener('change', onChange)
}

function getServerGlassMode(): GlassMode {
  return 'fallback'
}

function getGlassMode(): GlassMode {
  if (window.matchMedia(REDUCED_QUERY).matches) return 'none'
  // Match @samasante/liquid-glass's useSupportsBackdropUrl check so non-Blink browsers skip canvas/filter work.
  const nav = navigator as Navigator & { userAgentData?: unknown }
  const isBlink = nav.userAgentData != null || (
    /\b(?:Chrome|Chromium|Edg)\//.test(navigator.userAgent) &&
    !/\b(?:CriOS|EdgiOS|FxiOS|OPiOS)\b/.test(navigator.userAgent) &&
    !/iPhone|iPad|iPod/.test(navigator.userAgent)
  )
  return isBlink ? 'glass' : 'fallback'
}

function getFallbackStyle(frost: number, saturate: number, specular: number) {
  const blur = Math.max(0, frost)
  const backdropFilter = [
    blur > 0 ? `blur(${blur}px)` : '',
    saturate !== 1 ? `saturate(${saturate})` : '',
  ].filter(Boolean).join(' ') || 'none'
  const gain = Math.max(0, Math.min(1.5, specular))
  return {
    position: 'absolute' as const,
    inset: 0,
    borderRadius: 'inherit',
    backdropFilter,
    WebkitBackdropFilter: backdropFilter,
    boxShadow: [
      `inset 0 1px 0 rgba(255,255,255,${(0.55 * gain).toFixed(3)})`,
      `inset 0 0 0 1px rgba(255,255,255,${(0.12 * gain).toFixed(3)})`,
    ].join(', '),
  }
}

// Keep the lens behind the controls so refraction never distorts labels or hit targets.
export function DemoGlass({ clear = false, frost = clear ? 3 : 14 }: { clear?: boolean; frost?: number }) {
  const mode = useSyncExternalStore(subscribeGlassMode, getGlassMode, getServerGlassMode)
  const specular = clear ? .85 : .48
  const saturate = 1.45

  if (mode === 'none') return null

  if (mode === 'fallback') {
    return (
      <span
        aria-hidden="true"
        className={styles.glass}
        style={getFallbackStyle(frost, saturate, specular)}
      />
    )
  }

  return (
    <Glass aria-hidden="true" className={styles.glass}
      style={{ position: 'absolute', inset: 0, borderRadius: 'inherit' }}
      optics={{
        mapSize: 128, frost, saturate, specular,
        strength: clear ? .13 : .055, depth: .28, dispersion: .08, brightness: 0,
      }}>
      {/* A child selects the library’s backdrop material mode. */}
      <span />
    </Glass>
  )
}
