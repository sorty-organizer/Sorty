import { GithubIcon } from '@/components/github-icon'
import { MacDownload } from '@/components/mac-download'
import { GITHUB_URL } from '@/lib/site-metadata'
import { DesktopDemo } from './desktop-demo'

export function Hero() {
  return (
    <section>
      <div className="intro">
        <h1><span className="headline">Your <span className="folder" aria-hidden="true"><i /><i /><i /></span> files,</span>
          <span className="headline">
          <mark>finally</mark> organized.</span>
        </h1>
        <div className="actions">
          <MacDownload location="hero" />
          <a href={GITHUB_URL} target="_blank" rel="noreferrer" className="soft-button"
            data-analytics-action="source_opened" data-analytics-component="cta"
            data-analytics-location="hero" data-analytics-target="github_star">
            <GithubIcon width={21} /> GitHub <span>Free</span>
          </a>
          <div className="mentions">
            <a href="https://openmacapps.com/apps/sorty/" target="_blank" rel="noreferrer">
              <svg className="review-mac" viewBox="0 0 24 26" aria-hidden="true">
                <path d="M7 23h10l1 2H6z" />
                <rect x="1.5" y="2" width="21" height="18" rx="4" fill="none" stroke="currentColor" strokeWidth="2.5" />
                <path d="M2 15h20v4H2z" />
                <path d="M8 8v.7m1 2.4q3 3 6 0M15.5 8v.7" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
              </svg>
              <span>Reviewed by<strong>OpenMacApps</strong></span>
            </a>
            <a href="https://alternativeto.net/software/sorty/about/" target="_blank" rel="noreferrer">
              <svg className="alternative-arrows" viewBox="0 0 28 26" aria-hidden="true">
                <path d="M2 2h17l6 6-6 6v-4H2zM26 24H9l-6-6 6-6v4h17z" />
              </svg>
              <span>Listed on<strong>AlternativeTo</strong></span>
            </a>
          </div>
        </div>
      </div>
      <DesktopDemo />
    </section>
  )
}
