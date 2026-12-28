import Image from 'next/image'
import { Heart } from 'lucide-react'
import { MacDownload } from './mac-download'
import { sitePath } from '@/lib/site-paths'

export function Pricing() {
  return (
    <section id="pricing" className="closing">
      <Image src={sitePath('/sorty-icon.webp')} alt="" width={100} height={100} />
      <h2 className="display-title">Free and <mark>open source.</mark></h2>
      <p>All features included. Cloud AI providers may charge for usage.</p>
      <div className="actions">
        <MacDownload location="pricing" />
        <a href="https://github.com/sponsors/shirishpothi" target="_blank" rel="noreferrer"
          className="soft-button" data-analytics-action="support_opened" data-analytics-component="cta"
          data-analytics-location="pricing" data-analytics-target="github_sponsors">
          <Heart size={19} /> Donate
        </a>
      </div>
      <small>macOS 15 or later · Apple silicon and Intel</small>
    </section>
  )
}
