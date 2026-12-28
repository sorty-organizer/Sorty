import Link from 'next/link'
import { ArrowUpRight } from 'lucide-react'

export function Privacy() {
  return (
    <section id="privacy" className="privacy-block">
      <h2 className="display-title">Keep it<br /><mark>local.</mark></h2>
      <div>
        <p>Use Ollama or Apple Foundation Models to analyze files on your Mac. You choose which folders Sorty can access. App analytics are opt-in.</p>
        <p>Prefer cloud AI? File names and metadata go directly to your provider. Deep Scan includes file contents when enabled.</p>
        <Link href="/privacy-policy/">Read the privacy policy <ArrowUpRight size={18} /></Link>
      </div>
    </section>
  )
}
