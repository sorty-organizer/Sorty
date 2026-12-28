'use client'

import { usePathname } from 'next/navigation'
import { ChangelogIcon } from '@/components/changelog-icon'
import { SortyLogo } from '@/components/sorty-logo'
import { MacDownload } from '@/components/mac-download'
import { sitePath } from '@/lib/site-paths'
import { CURRENT_VERSION } from '@/lib/site-metadata'

function QuestionsIcon() {
  return (
    <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" fill="currentColor">
      <path d="M6 2.5h12a5 5 0 0 1 5 5v8a5 5 0 0 1-5 5h-8l-4.1 2.6c-.7.4-1.4 0-1.4-.8v-2.1A5 5 0 0 1 1 15.5v-8a5 5 0 0 1 5-5Z" />
      <path d="M6.5 9h11M6.5 13.5h7" stroke="var(--background)" strokeWidth="2" strokeLinecap="round" />
    </svg>
  )
}

export function SiteNav() {
  const pathname = usePathname().replace(/\/$/, '')

  return (
    <header className="masthead">
      <span className="masthead-blur" aria-hidden="true" />
      <div className="site-brand">
        <a href={sitePath('/')} data-analytics-action="navigation_opened" data-analytics-component="logo" data-analytics-location="navigation" data-analytics-target="home">
          <SortyLogo />
        </a>
        <a className="version" href={sitePath('/changelog/#version-' + CURRENT_VERSION.replaceAll('.', '-'))}
          aria-label={`What's new in Sorty ${CURRENT_VERSION}`}>v{CURRENT_VERSION}</a>
      </div>
      <nav aria-label="Main">
        {[
          { label: 'FAQs', href: '/faqs/', name: 'faq', Icon: QuestionsIcon },
          { label: 'Changelog', href: '/changelog/', name: 'changelog', Icon: ChangelogIcon },
        ].filter(({ href }) => href !== pathname + '/').map(({ label, href, name, Icon }) => (
          <a key={href} data-page={name} href={sitePath(href)} data-analytics-action="navigation_opened" data-analytics-component="text_link" data-analytics-location="navigation" data-analytics-target={label}>
            <Icon />{label}
          </a>
        ))}
        <MacDownload location="navigation" />
      </nav>
    </header>
  )
}
