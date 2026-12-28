import Image from 'next/image'
import { MacDownload } from './mac-download'
import { sitePath } from '@/lib/site-paths'

export function Pricing() {
  return (
    <section id="pricing" className="closing reveal">
      <h2 className="sr-only">Free and open source</h2>
      <MacDownload location="pricing" />
      <small>
        <Image src={sitePath('/macos-finder-40.webp')} width={20} height={20} alt="" />
        macOS 15 or later
      </small>
    </section>
  )
}
