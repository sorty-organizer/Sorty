'use client'

import { useEffect } from 'react'
import { usePathname } from 'next/navigation'

export function RevealObserver() {
  const pathname = usePathname()

  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          // Only hide offscreen content once we know the observer is running.
          if (!entry.isIntersecting) {
            entry.target.classList.add('is-pending')
            continue
          }

          entry.target.classList.remove('is-pending')
          entry.target.classList.add('is-visible')
          observer.unobserve(entry.target)
        }
      },
      { threshold: 0 },
    )

    const frame = window.requestAnimationFrame(() => {
      document
        .querySelectorAll<HTMLElement>('.reveal:not(.is-visible)')
        .forEach((element) => observer.observe(element))
    })

    return () => {
      window.cancelAnimationFrame(frame)
      observer.disconnect()
    }
  }, [pathname])

  return null
}
