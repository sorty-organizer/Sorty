import { Glass } from '@samasante/liquid-glass'
import styles from './desktop.module.css'

// Keep the lens behind the controls so refraction never distorts labels or hit targets.
export function DemoGlass({ clear = false, frost = clear ? 3 : 14 }: { clear?: boolean; frost?: number }) {
  return (
    <Glass aria-hidden="true" className={styles.glass}
      style={{ position: 'absolute', inset: 0, borderRadius: 'inherit' }}
      optics={{
        mapSize: 128, frost, saturate: 1.45, specular: clear ? .85 : .48,
        strength: clear ? .13 : .055, depth: .28, dispersion: .08, brightness: 0,
      }}>
      {/* A child selects the library’s backdrop material mode. */}
      <span />
    </Glass>
  )
}
