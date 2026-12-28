'use client'

import { useEffect, useRef, useState } from 'react'
import { usePathname } from 'next/navigation'
import { ChangelogIcon } from '@/components/changelog-icon'
import { GithubIcon } from '@/components/github-icon'
import { SortyLogo } from '@/components/sorty-logo'
import { MacDownload } from '@/components/mac-download'
import { sitePath } from '@/lib/site-paths'
import { GITHUB_URL } from '@/lib/site-metadata'

export function SiteNav() {
  const pathname = usePathname().replace(/\/$/, '')

  const header = useRef<HTMLElement>(null)
  const [heroGitHubVisible, setHeroGitHubVisible] = useState(pathname === '')

  useEffect(() => {
    const button = document.getElementById('hero-github')
    const masthead = header.current
    if (!button || !masthead) return

    // Exclude the area covered by the sticky header, including after a resize.
    let observer: IntersectionObserver | undefined
    const resize = new ResizeObserver(() => {
      observer?.disconnect()
      observer = new IntersectionObserver(([entry]) => {
        setHeroGitHubVisible(entry.isIntersecting)
      }, { rootMargin: `-${masthead.offsetHeight}px 0px 0px` })
      observer.observe(button)
    })
    resize.observe(masthead)
    return () => {
      resize.disconnect()
      observer?.disconnect()
    }
  }, [])

  return (
    <header ref={header} className="masthead">
      <span className="masthead-blur" aria-hidden="true" />
      <a className="site-brand" href={sitePath('/')} data-analytics-action="navigation_opened" data-analytics-component="logo" data-analytics-location="navigation" data-analytics-target="home">
        <SortyLogo />
      </a>
      <nav aria-label="Main">
        <a data-page="github" data-hero-visible={heroGitHubVisible} href={GITHUB_URL} target="_blank" rel="noreferrer"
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
