import type { ReactNode } from 'react'
import { SiteFooter } from '@/components/site-footer'
import { SiteNav } from '@/components/site-nav'

export function GuidePage({ title, lead, children }: {
  title: string
  lead: ReactNode
  children: ReactNode
}) {
  return (
    <main className="document-page guide-page relative min-h-screen overflow-x-clip">
      <SiteNav />
      <div className="mx-auto max-w-[832px] px-6 pt-12 pb-24 sm:px-8 sm:pt-20">
        <header>
          <h1 className="text-[min(15vw,3.75rem)] leading-none font-bold sm:text-8xl">{title}</h1>
          <div className="document-lead mt-3 text-pretty text-xl leading-7 text-muted-foreground">{lead}</div>
        </header>
        <div className="guide-body mt-12 space-y-16">{children}</div>
      </div>
      <SiteFooter />
    </main>
  )
}
