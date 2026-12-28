import { GithubIcon } from '@/components/github-icon'
import { MacDownload } from '@/components/mac-download'
import { GITHUB_URL } from '@/lib/site-metadata'
import { DesktopDemo } from './desktop-demo'

export function Hero() {
  return (
    <section id="top">
      <div className="intro">
        <h1>Your <span className="folder" aria-hidden="true"><i /></span> files,<br />
          <mark>finally</mark> organized.</h1>
        <div className="actions">
          <MacDownload location="hero" />
          <a href={GITHUB_URL} target="_blank" rel="noreferrer" className="soft-button"
            data-analytics-action="source_opened" data-analytics-component="cta"
            data-analytics-location="hero" data-analytics-target="github_star">
            <GithubIcon width={21} /> GitHub <span>Free</span>
          </a>
        </div>
      </div>
      <DesktopDemo />
    </section>
  )
}
