'use client'

import { useState } from 'react'
import Image from 'next/image'
import { Activity, CopyCheck, Eye, History, PenLine, Settings, WandSparkles } from 'lucide-react'
import { sitePath } from '@/lib/site-paths'

const views = [
  {
    title: 'Preview', icon: Eye, image: 'apply',
    caption: 'Check each proposed name and destination before you apply the plan.',
    alt: 'A folder tree with proposed file moves in Sorty.',
  },
  {
    title: 'Duplicates', icon: CopyCheck, image: 'duplicates',
    caption: 'Compare matching files side by side and decide which copies to keep.',
    alt: 'Sorty showing a group of duplicate files for review.',
  },
  {
    title: 'Health', icon: Activity, image: 'health',
    caption: 'See which folders are getting cluttered and check on your automations.',
    alt: 'Workspace Health showing folder activity and recent changes.',
  },
  {
    title: 'AI models', icon: Settings, image: 'settings',
    caption: 'Connect your preferred AI provider or run a model locally on your Mac.',
    alt: 'Sorty settings for choosing an AI provider and model.',
  },
]

export function Features() {
  const [view, setView] = useState(views[0])
  return (
    <section id="features" className="tour">
      <div className="benefits">
        {[
          { icon: WandSparkles, title: 'Start in Finder', text: 'Right-click a folder and tell Sorty how to group your files. Try “Sort receipts by month.”' },
          { icon: PenLine, title: 'Make it yours', text: 'Let AI suggest names and folders. Edit the plan and Sorty learns from your choices.' },
          { icon: History, title: 'Take it back', text: 'Changed your mind? Open History to undo the moves and renames from a previous sort.' },
        ].map(({ icon: Icon, title, text }) => (
          <div key={title}>
            <Icon size={36} strokeWidth={2.4} />
            <h2>{title}</h2>
            <p>{text}</p>
          </div>
        ))}
      </div>
      <div className="switcher" role="group" aria-label="Explore Sorty">
        {views.map(item => (
          <button key={item.image} aria-pressed={item === view} onClick={() => setView(item)}>
            <item.icon size={18} />{item.title}
          </button>
        ))}
      </div>
      <figure>
        <Image key={view.image} src={sitePath(`/sorty-${view.image}.webp`)} alt={view.alt} width={1102} height={754} />
        <figcaption aria-live="polite">{view.caption}</figcaption>
      </figure>
    </section>
  )
}
