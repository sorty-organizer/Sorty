'use client'

import { useEffect, useRef, type ReactNode } from 'react'
import { X } from 'lucide-react'
import styles from './features.module.css'

export function FeatureDialog({ id, label, children }: { id: string; label: string; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null)

  useEffect(() => {
    const dialog = ref.current!
    const sync = () => {
      if (location.hash === '#' + id) {
        dialog.showModal()
        dialog.scrollTop = 0
      } else if (dialog.open) {
        dialog.close()
      }
    }
    sync()
    window.addEventListener('hashchange', sync)
    return () => window.removeEventListener('hashchange', sync)
  }, [id])

  return (
    <dialog id={id} ref={ref} aria-label={label} className={styles.dialog}
      onClick={event => {
        if (event.target === event.currentTarget) event.currentTarget.close()
      }}
      onClose={() => {
        if (location.hash === '#' + id) history.replaceState(history.state, '', location.pathname + location.search)
      }}>
      <div className={styles.content}>
        <button type="button" className={styles.close} aria-label="Close" onClick={() => ref.current?.close()}>
          <X size={21} />
        </button>
        {children}
      </div>
    </dialog>
  )
}
