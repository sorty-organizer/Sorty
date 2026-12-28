import Image from 'next/image'
import { sitePath } from '@/lib/site-paths'
import { DemoGlass } from './demo-glass'
import styles from './desktop.module.css'

const apps = [
  { name: 'Finder', icon: '/macos-finder-40.webp' },
  { name: 'Sorty', icon: '/sorty-icon-288.webp' },
] as const
export type DockItem = typeof apps[number]['name']

export function DemoDock({ active, onOpen }: {
  active?: DockItem
  onOpen: (app: DockItem) => void
}) {
  return (
    <div className={styles.dock} role="group" aria-label="Demo Dock">
      <DemoGlass clear />
      {apps.map(({ name, icon }) => (
        <button key={name} aria-label={name} data-active={name === active} onClick={event => {
          if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
            event.currentTarget.animate([{ translate: '0' }, { translate: '0 -22%' }, { translate: '0' }],
              { duration: 320, easing: 'ease-in-out' })
          }
          onOpen(name)
        }}>
          <span className={styles.icon}>
            <Image src={sitePath(icon)} width={96} height={96} alt="" draggable={false} />
          </span>
          <span className={styles.tooltip} aria-hidden="true">{name}</span>
        </button>
      ))}
    </div>
  )
}
