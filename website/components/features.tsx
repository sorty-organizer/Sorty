import Image from 'next/image'
import { sitePath } from '@/lib/site-paths'
import { FeatureDialog } from './feature-dialog'
import { AiPrompts } from './ai-prompts'
import { Faq } from './faq'
import { Privacy } from './privacy'
import styles from './features.module.css'

const features = [
  {
    id: 'sorting', first: 'Smart', second: 'folders',
    detail: 'Right-click a folder in Finder and tell Sorty how you want it organized. Try “Group my receipts by month.”',
    icon: <>
      <path d="M5 36V12q0-4 5-4h14l7 7h22q5 0 5 5v16" />
      <g className={styles.sheet}>
        <rect x="14" y="19" width="34" height="28" rx="3" fill="var(--background)" />
        <path d="M21 26h15" strokeWidth="3" />
      </g>
      <path className={styles.cover} fill="var(--background)" d="M4 29q0-4 4-4h48q4 0 4 4l-3 21q-.5 5-6 5H13q-5 0-6-5Z" />
    </>,
  },
  {
    id: 'preview', first: 'Preview', second: 'every move',
    detail: 'Review suggested names and destinations side by side. Edit the plan before Sorty moves a single file.',
    image: 'apply', alt: 'Sorty showing a proposed folder tree and file moves.',
    icon: <>
      <path d="M3 32Q14 12 32 12T61 32Q50 52 32 52T3 32Z" />
      <g className={styles.pupil} stroke="none">
        <circle cx="32" cy="32" r="10" fill="currentColor" />
        <circle cx="35" cy="29" r="2.5" fill="var(--background)" />
      </g>
    </>,
  },
  {
    id: 'duplicates', first: 'Find', second: 'duplicates',
    detail: 'Compare matching files before you choose which copies to keep.',
    image: 'duplicates', alt: 'Sorty comparing duplicate files.',
    icon: <>
      <rect className={styles.back} x="9" y="6" width="34" height="42" rx="6" />
      <g className={styles.front}>
        <rect x="21" y="16" width="34" height="42" rx="6" fill="var(--background)" />
        <path d="M30 32h16M30 41h10" />
      </g>
    </>,
  },
  {
    id: 'undo', first: 'Easy', second: 'undo',
    detail: 'Open History, choose a previous sort and undo its moves and renames. The files must still be available to restore them.',
    icon: <>
      <path d="M7 23A26 26 0 1 1 8 43M6 10v14h14" />
      <path className={styles.minute} d="M32 32V16" />
      <path className={styles.hour} d="M32 32l10 6" />
    </>,
  },
  {
    id: 'watched', first: 'Watched', second: 'folders',
    detail: 'Keep an eye on Downloads or another busy folder. Choose how Sorty should handle new arrivals and check folder activity in Workspace Health.',
    image: 'health', alt: 'Workspace Health with folder activity and automation status.',
    icon: <>
      <g className={styles.bell}>
        <path d="M34 9Q14 7 14 30q0 9-6 14-3 4 2 4h44q5 0 2-4-6-5-6-14v-5" />
        <path className={styles.clapper} d="M24 49a8 8 0 0 0 16 0" />
      </g>
      <circle className={styles.dot} cx="50" cy="12" r="9" fill="currentColor" stroke="none" />
    </>,
  },
  {
    id: 'models', first: 'Choose', second: 'your AI',
    detail: 'Connect a provider like OpenAI or Anthropic, or run a model locally with Ollama or Apple Foundation Models.',
    image: 'settings', alt: 'Sorty settings for selecting an AI model.',
    icon: <>
      <rect x="5" y="7" width="54" height="50" rx="9" />
      <path d="M15 23h34M15 41h34" />
      <circle className={styles.slider} cx="40" cy="23" r="6" fill="currentColor" stroke="none" />
      <circle className={styles.slider} cx="24" cy="41" r="6" fill="currentColor" stroke="none" />
    </>,
  },
  {
    id: 'privacy', first: 'Local', second: 'processing',
    icon: <>
      <path d="M19 28V18a13 13 0 1 1 26 0v10" />
      <rect x="10" y="26" width="44" height="32" rx="7" fill="var(--background)" />
      <path className={styles.keyhole} d="M32 40v6" strokeWidth="6" />
      <path className={styles.check} pathLength="1" d="m24 42 6 6 11-12" />
    </>,
  },
  {
    id: 'native', first: 'Native', second: 'Mac app',
    detail: 'Sorty is built with SwiftUI for macOS 15 or later. It works on Apple silicon and Intel Macs, with shortcuts in Finder and the menu bar.',
    icon: <>
      <defs>
        <clipPath id="native-bolt"><path d="M38 3 12 36h17l-4 25 27-35H34Z" /></clipPath>
      </defs>
      <path d="M38 3 12 36h17l-4 25 27-35H34Z" fill="currentColor" strokeWidth="3" />
      <g clipPath="url(#native-bolt)">
        <path className={styles.glint} d="M8 -3 56 -21" stroke="var(--background)" strokeWidth="11" />
      </g>
    </>,
  },
]

export function Features() {
  return (
    <section id="features" aria-label="Sorty features" className={styles.grid}>
      {features.map(({ id, first, second, icon, detail, image, alt }) => (
        <div key={id}>
          <a href={'#' + id} aria-haspopup="dialog" className={styles.feature}>
            <svg viewBox="0 0 64 64" fill="none" stroke="currentColor" strokeWidth="4.2"
              strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{icon}</svg>
            <h2>{first}<br />{second}</h2>
            {id === 'native' && (
              <svg className={styles.loop} viewBox="0 0 162 58" fill="none" aria-hidden="true">
                <path pathLength="1" d="M5 11C62 -4 157 2 157 29Q157 47 63 55" />
              </svg>
            )}
          </a>
          <FeatureDialog id={id} label={first + ' ' + second}>
            {id === 'privacy' ? <Privacy /> : <>
              <h2>{first} {second}</h2>
              <p>{detail}</p>
              {image && <Image src={sitePath('/sorty-' + image + '.webp')} alt={alt} width={1102} height={754} />}
            </>}
          </FeatureDialog>
        </div>
      ))}
      <FeatureDialog id="faq" label="FAQs"><Faq /></FeatureDialog>
      <FeatureDialog id="ask-ai" label="Ask your AI about Sorty"><AiPrompts /></FeatureDialog>
    </section>
  )
}
