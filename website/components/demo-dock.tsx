import Image from 'next/image'
import { sitePath } from '@/lib/site-paths'
import { DemoGlass } from './demo-glass'
import styles from './desktop.module.css'

const apps = [
  { name: 'Finder', icon: '/macos-finder-40.webp' },
  { name: 'Sorty', icon: '/sorty-icon-288.webp' },
] as const
const sortyIconSrcSet = `${sitePath('/sorty-icon-128.webp')} 128w, ${sitePath('/sorty-icon-288.webp')} 288w`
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
            {name === 'Sorty' ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img
                src={sitePath(icon)}
                srcSet={sortyIconSrcSet}
                sizes="(max-width: 600px) 10.2vw, 62px"
                width={96}
                height={96}
                alt=""
                draggable={false}
                loading="lazy"
                decoding="async"
              />
            ) : (
              <Image src={sitePath(icon)} width={96} height={96} alt="" draggable={false} />
            )}
          </span>
          <span className={styles.tooltip} aria-hidden="true">{name}</span>
        </button>
      ))}
    </div>
  )
}
