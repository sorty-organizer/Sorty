import { preload } from 'react-dom'
import { SiteNav } from '@/components/site-nav'
import { Hero } from '@/components/hero'
import { Features } from '@/components/features'
import { Pricing } from '@/components/pricing'
import { SiteFooter } from '@/components/site-footer'
import { StructuredData } from '@/components/structured-data'
import { sitePath } from '@/lib/site-paths'

export default function Page() {
  preload(sitePath('/desktop/golden-gate-dark-mobile.webp'), {
    as: 'image',
    fetchPriority: 'high',
    media: '(max-width: 600px) and (prefers-color-scheme: dark)',
  })
  preload(sitePath('/desktop/golden-gate-mobile.webp'), {
    as: 'image',
    fetchPriority: 'high',
    media: '(max-width: 600px) and (not (prefers-color-scheme: dark))',
  })
  preload(sitePath('/desktop/golden-gate-dark.webp'), {
    as: 'image',
    fetchPriority: 'high',
    media: '(not (max-width: 600px)) and (prefers-color-scheme: dark)',
  })
  preload(sitePath('/desktop/golden-gate.webp'), {
    as: 'image',
    fetchPriority: 'high',
    media: '(not (max-width: 600px)) and (not (prefers-color-scheme: dark))',
  })

  return (
    <main id="top" className="relative min-h-screen overflow-x-clip">
      <StructuredData />
      <SiteNav />
      <Hero />
      <Features />
      <Pricing />
      <SiteFooter creditDemo />
    </main>
  )
}
