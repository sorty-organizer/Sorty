'use client'

import styles from './features.module.css'

function observeLoop(svg: SVGSVGElement) {
  if (!('IntersectionObserver' in window)) return
  const observer = new IntersectionObserver(([entry]) => {
    svg.dataset.visible = String(entry.isIntersecting)
  })
  observer.observe(svg)
  return () => observer.disconnect()
}

export function NativeLoop() {
  return (
    <svg ref={observeLoop} className={styles.loop} viewBox="0 0 176 55" preserveAspectRatio="none" fill="none" aria-hidden="true">
      <path d="M28 9.5C34 6 75.5 0 107 2S167 7 172.5 23.5 127 49 83 52 -2.5 51 4.5 31.5 93.5 1.6 123 7" />
    </svg>
  )
}
