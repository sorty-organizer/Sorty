import type { ReactNode } from 'react'
import { ArrowDown, ShieldCheck } from 'lucide-react'
import { Reveal } from '@/components/reveal'
import { SiteNav } from '@/components/site-nav'
import { SiteFooter } from '@/components/site-footer'

interface TocItem {
  id: string
  label: string
}

interface LegalPageProps {
  title: string
  updated: string
  updatedISO: string
  summary: ReactNode
  toc: TocItem[]
  children: ReactNode
}

export function LegalPage({ title, updated, updatedISO, summary, toc, children }: LegalPageProps) {
  return (
    <main className="document-page relative min-h-screen overflow-x-clip">
      <SiteNav />
      <article className="mx-auto max-w-[832px] px-6 pt-12 pb-24 sm:px-8 sm:pt-20">
        <header className="mb-12">
          <h1 className="mb-3 text-balance text-[min(11vw,6rem)] leading-none font-bold">{title}</h1>
          <p className="document-date text-lg text-muted-foreground sm:text-xl">
            Last updated <time dateTime={updatedISO}>{updated}</time>
          </p>
        </header>
        <div className="policy-intro">
          <h2 className="flex items-center gap-2 text-2xl font-bold">
            <ShieldCheck aria-hidden="true" className="policy-shield size-7 text-primary" />
            The short version
          </h2>
          <p className="mt-3 text-pretty text-lg leading-7 sm:text-xl">
            {summary}
          </p>
          <details className="group mt-8 border-y-2 border-border">
            <summary className="flex cursor-pointer list-none items-center gap-4 py-4 text-xl font-bold text-muted-foreground transition-colors group-open:text-foreground hover:text-foreground">
              <span aria-hidden="true" className="relative grid size-5 place-items-center">
                <span className="absolute h-0.5 w-4 bg-current" />
                <span className="absolute h-4 w-0.5 bg-current group-open:rotate-90 motion-safe:transition-transform motion-safe:duration-300" />
              </span>
              On this page
            </summary>
            <nav aria-label="On this page">
              <ol className="grid gap-x-6 pb-5 sm:grid-cols-2">
                {toc.map(({ id, label }, index) => (
                  <li key={id}>
                    <a
                      href={`#${id}`}
                      className="group/link flex items-center gap-2 py-2 text-muted-foreground transition-colors hover:text-foreground focus-visible:text-foreground"
                      data-analytics-action="legal_section_opened"
                      data-analytics-component="table_of_contents"
                      data-analytics-location="legal_page"
                      data-analytics-target={id}
                    >
                      <span className="w-7 text-primary tabular-nums">{index + 1}.</span>
                      {label}
                      <ArrowDown aria-hidden="true" className="size-4 opacity-0 group-hover/link:opacity-100 group-focus-visible/link:opacity-100 motion-safe:-translate-y-1 motion-safe:transition motion-safe:group-hover/link:translate-y-0 motion-safe:group-focus-visible/link:translate-y-0" />
                    </a>
                  </li>
                ))}
              </ol>
            </nav>
          </details>
        </div>
        <div className="legal-prose mt-12 space-y-12 text-lg leading-7 text-muted-foreground [overflow-wrap:anywhere] [&_h2]:text-3xl [&_h2]:font-bold [&_li]:marker:text-primary [&_a]:underline">
          {children}
        </div>
      </article>
      <SiteFooter />
    </main>
  )
}

interface SectionProps {
  id?: string
  heading: string
  children: ReactNode
}

export function LegalSection({ id, heading, children }: SectionProps) {
  return (
    <div id={id} className="scroll-mt-28">
      <Reveal>
        <h2 className="text-lg font-medium text-foreground">{heading}</h2>
        <div className="mt-3 space-y-3">{children}</div>
      </Reveal>
    </div>
  )
}
