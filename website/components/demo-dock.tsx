import Image from 'next/image'
import { useRef, type PointerEvent } from 'react'
import { sitePath } from '@/lib/site-paths'
import styles from './desktop.module.css'

const apps = ['Finder', 'Photos', 'Calendar', 'Notes', 'Sorty', 'Downloads', 'Trash'] as const
export type DockItem = typeof apps[number]

function Icon({ app, date }: { app: DockItem; date: Date | null }) {
  switch (app) {
    case 'Calendar':
      return <span className={styles.calendar}>
        <span>{date?.toLocaleDateString('en-US', { weekday: 'short' }) ?? 'Mon'}</span>
        {date?.getDate() ?? 1}
      </span>
    case 'Photos':
      return <span className={styles.photos}>
        {['#ffa101','#ffe000','#82d024','#00bb9e','#009bee','#8159bf','#ef307e','#ff4d01'].map((color, i) =>
          <i key={color} style={{ background: color, transform: `rotate(${45 * i}deg)` }} />)}
      </span>
    case 'Notes':
      return <span className={styles.notes} />
    default:
      const src = { Finder: 'macos-finder-40.webp', Sorty: 'sorty-icon.webp', Downloads: 'desktop/folder.svg', Trash: 'desktop/trash.svg' }
      return <Image src={sitePath('/' + src[app])} width={96} height={96} alt="" draggable={false} />
  }
}

export function DemoDock({ date, active, onOpen }: {
  date: Date | null
  active?: DockItem
  onOpen: (app: DockItem) => void
}) {
  const dock = useRef<HTMLDivElement>(null)

  // Measure from the resting slots, so resizing a neighbor never moves the
  // point used to calculate its magnification.
  function magnify(event?: PointerEvent<HTMLDivElement>) {
    if (!dock.current || event?.pointerType === 'touch') return
    const enabled = event && !window.matchMedia('(prefers-reduced-motion: reduce), (max-width: 600px)').matches
    const { left, width } = dock.current.getBoundingClientRect()
    const slot = parseFloat(getComputedStyle(dock.current).fontSize) * 6.55
    const pointer = enabled ? (event.clientX - left - width / 2) / slot : 0
    dock.current.querySelectorAll('button').forEach((item, index) => {
      const distance = index - (apps.length - 1) / 2 - pointer
      const weight = enabled ? Math.exp(-(distance ** 2) / 1.55) : 0
      item.style.setProperty('--scale', String(1 + .5 * weight))
    })
  }

  return (
    <div ref={dock} className={styles.dock} role="group" aria-label="Demo Dock"
      onPointerMove={magnify} onPointerLeave={() => magnify()}>
      {apps.map(app => (
        <button key={app} aria-label={app} data-active={app === active} onClick={event => {
          if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
            event.currentTarget.animate([{ translate: '0' }, { translate: '0 -26%' }, { translate: '0' }],
              { duration: 360, easing: 'ease-in-out' })
          }
          onOpen(app)
        }}>
          <span className={styles.icon} aria-hidden="true"><Icon app={app} date={date} /></span>
          <span className={styles.tooltip} aria-hidden="true">{app}</span>
        </button>
      ))}
    </div>
  )
}
