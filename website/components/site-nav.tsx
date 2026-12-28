'use client'

import { usePathname } from 'next/navigation'
import { useEffect, useState } from 'react'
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

function ChangelogIcon() {
  return (
    <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" fill="currentColor">
      <rect x="3" y="1" width="18" height="22" rx="4" />
      <path d="M7 7h10M7 12h10M7 17h6" stroke="var(--background)" strokeWidth="2" strokeLinecap="round" />
    </svg>
  )
}

export function SiteNav() {
  const pathname = usePathname().replace(/\/$/, '')
  const [pinned, setPinned] = useState(false)
  useEffect(() => {
    const update = () => setPinned(window.scrollY > 12)
    update()
    window.addEventListener('scroll', update, { passive: true })
    return () => window.removeEventListener('scroll', update)
  }, [])

  return (
    <header className="masthead" data-pinned={pinned}>
      <a href={sitePath('/')} className="flex items-start gap-2" data-analytics-action="navigation_opened" data-analytics-component="logo" data-analytics-location="navigation" data-analytics-target="home">
        <SortyLogo />
        <span className="version">v{CURRENT_VERSION}</span>
      </a>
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
