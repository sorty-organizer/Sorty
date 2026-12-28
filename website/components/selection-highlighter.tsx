'use client'

import { useEffect } from 'react'
import type { HighlightOptions } from '@highlighters/core'

const SORTY_SELECTION_HIGHLIGHT: HighlightOptions = {
  color: '#4f8cff',
  opacity: 0.58,
  vivid: true,
  tip: {
    type: 'chisel',
    angle: 8,
    overshoot: 1,
    overshootJitter: 0.75,
  },
  ink: {
    flow: 0.5,
    viscosity: 0.5,
    feathering: 0.2,
    streakiness: 0.22,
    dryout: 0.04,
    startEndBuildup: 0.12,
    flowFade: 0.12,
  },
  edge: {
    waviness: 1,
    frequency: 22,
    roughness: 0.2,
    cap: 'round',
    radius: 4,
  },
  paper: {
    absorbency: 0.18,
  },
  glow: {
    enabled: true,
    intensity: 0.1,
    spread: 4,
    color: '#6ea2ff',
  },
  snap: 'none',
  fadeOnClear: true,
  animation: {
    draw: false,
  },
}

function isCoarsePointer(): boolean {
  if (typeof window.matchMedia !== 'function') return false
  try {
    return (
      window.matchMedia('(pointer: coarse)').matches ||
      window.matchMedia('(hover: none)').matches
    )
  } catch {
    return false
  }
}

export function SelectionHighlighter() {
  useEffect(() => {
    if (isCoarsePointer()) return

    let cancelled = false
    let loading = false
    let handle: { remove: () => void } | null = null
    let idleId: number | null = null
    let timeoutId: number | null = null

    const cancelScheduled = () => {
      if (idleId !== null && typeof window.cancelIdleCallback === 'function') {
        window.cancelIdleCallback(idleId)
        idleId = null
      }
      if (timeoutId !== null) {
        window.clearTimeout(timeoutId)
        timeoutId = null
      }
    }

    const onPointerDown = (event: PointerEvent) => {
      if (event.pointerType === 'touch') return
      load()
    }

    const removeTriggers = () => {
      document.removeEventListener('pointerdown', onPointerDown, true)
      document.removeEventListener('selectionchange', load)
    }

    const load = () => {
      if (cancelled || loading) return
      loading = true
      cancelScheduled()
      removeTriggers()

      void import('@highlighters/core')
        .then(({ highlightSelection }) => {
          if (cancelled || isCoarsePointer()) return
          handle = highlightSelection(SORTY_SELECTION_HIGHLIGHT)
          document.documentElement.dataset.highlighterReady = 'true'
        })
        .catch(() => {
          // Leave native selection visible if the lazy chunk fails to load.
        })
    }

    if (document.getSelection()?.isCollapsed === false) {
      load()
    } else {
      document.addEventListener('pointerdown', onPointerDown, true)
      document.addEventListener('selectionchange', load)
      if (typeof window.requestIdleCallback === 'function') {
        idleId = window.requestIdleCallback(load, { timeout: 2000 })
      } else {
        timeoutId = window.setTimeout(load, 1000)
      }
    }

    return () => {
      cancelled = true
      cancelScheduled()
      removeTriggers()
      handle?.remove()
      handle = null
      delete document.documentElement.dataset.highlighterReady
    }
  }, [])

  return null
}
