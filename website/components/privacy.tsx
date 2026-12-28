import { sitePath } from '@/lib/site-paths'
import { ArrowUpRight } from 'lucide-react'

export function Privacy() {
  return (
    <section className="privacy-block">
      <h2 className="text-3xl font-bold">Keep it local</h2>
      <div>
        <p>Use Ollama or Apple Foundation Models to analyze files on your Mac. You choose which folders Sorty can access. App analytics are opt-in.</p>
        <p>Prefer cloud AI? File names and metadata go directly to your provider. Deep Scan includes file contents when enabled.</p>
        <a href={sitePath('/privacy-policy/')}>Read the privacy policy <ArrowUpRight aria-hidden="true" className="action-arrow" size={18} /></a>
      </div>
    </section>
  )
}
