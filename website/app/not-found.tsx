import { ArrowLeft } from 'lucide-react'
import { SiteNav } from '@/components/site-nav'
import { sitePath } from '@/lib/site-paths'

export default function NotFound() {
  return (
    <main className="document-page grid min-h-svh grid-rows-[auto_1fr] [&>.masthead]:w-full">
      <SiteNav />
      <section className="missing-page flex flex-col items-center justify-center px-6 pb-24 text-center">
        <svg aria-hidden="true" viewBox="0 0 80 72" className="mb-5 w-28 overflow-visible" fill="none" stroke="currentColor" strokeWidth="5" strokeLinejoin="round">
          <path d="M7 43V18q0-6 6-6h16l8 8h30q6 0 6 6v17" />
          <g className="missing-sheet" transform="translate(0 -9)">
            <rect x="22" y="14" width="36" height="41" rx="5" fill="var(--background)" />
            <path d="M34 25q0-5 6-5c7 0 8 7 3 9l-3 2" strokeWidth="3.5" strokeLinecap="round" />
            <circle cx="40" cy="36" r="2" stroke="none" fill="currentColor" />
          </g>
          <path className="missing-cover" fill="var(--background)" d="M4 37q0-5 5-5h62q5 0 5 5l-4 23q-1 5-7 5H15q-6 0-7-5Z" />
        </svg>
        <h1 className="text-7xl leading-none font-bold sm:text-8xl">404</h1>
        <p className="document-lead mt-4 text-xl text-muted-foreground">This folder is empty.</p>
        <a
          href={sitePath('/')}
          className="btn-download group mt-8"
          data-analytics-action="not_found_returned_home"
          data-analytics-component="return_button"
          data-analytics-location="not_found"
          data-analytics-target="home"
        >
          <ArrowLeft aria-hidden="true" className="size-5 motion-safe:transition-transform motion-safe:duration-300 motion-safe:group-hover:-translate-x-1 motion-safe:group-focus-visible:-translate-x-1" />
          Back to Sorty
        </a>
      </section>
    </main>
  )
}
