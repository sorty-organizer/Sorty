'use client'

import { usePathname } from 'next/navigation'
import { ChangelogIcon } from '@/components/changelog-icon'
import { GithubIcon } from '@/components/github-icon'
import { SortyLogo } from '@/components/sorty-logo'
import { MacDownload } from '@/components/mac-download'
import { sitePath } from '@/lib/site-paths'
import { GITHUB_URL } from '@/lib/site-metadata'

export function SiteNav() {
  const pathname = usePathname().replace(/\/$/, '')

  return (
    <header className="masthead">
      <span className="masthead-blur" aria-hidden="true" />
      <a className="site-brand" href={sitePath('/')} data-analytics-action="navigation_opened" data-analytics-component="logo" data-analytics-location="navigation" data-analytics-target="home">
        <SortyLogo />
      </a>
      <nav aria-label="Main">
        <a data-page="github" href={GITHUB_URL} target="_blank" rel="noreferrer"
          data-analytics-action="navigation_opened" data-analytics-component="text_link" data-analytics-location="navigation" data-analytics-target="GitHub">
          <GithubIcon width={22} height={22} />GitHub
        </a>
        {pathname !== '/changelog' && (
          <a data-page="changelog" href={sitePath('/changelog/')}
            data-analytics-action="navigation_opened" data-analytics-component="text_link" data-analytics-location="navigation" data-analytics-target="Changelog">
            <ChangelogIcon />Changelog
          </a>
        )}
        <MacDownload location="navigation" />
      </nav>
    </header>
  )
}
