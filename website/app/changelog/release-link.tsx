'use client'

import { useEffect } from 'react'

// Expand linked notes on initial navigation and browser history changes.
export function ReleaseLink() {
  useEffect(() => {
    function openRelease() {
      const release = document.getElementById(window.location.hash.slice(1))
      if (release instanceof HTMLDetailsElement) {
        release.open = true
        release.scrollIntoView({ behavior: 'instant' })
      }
    }

    openRelease()
    window.addEventListener('hashchange', openRelease)
    return () => window.removeEventListener('hashchange', openRelease)
  }, [])

  return null
}
