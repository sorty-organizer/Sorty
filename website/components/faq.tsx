'use client'

import { useState } from 'react'
import { cn } from '@/lib/utils'
import { FAQS } from '@/components/faq-data'
import { trackWebInteraction } from '@/lib/analytics'

function FaqItem({ id, q, a }: { id: string; q: string; a: string }) {
  const [open, setOpen] = useState(false)
  const toggle = () => {
    const nextOpen = !open
    setOpen(nextOpen)
    trackWebInteraction({
      action: nextOpen ? 'faq_opened' : 'faq_closed',
      component: 'faq_item',
      location: 'faq',
      target: id,
      outcome: nextOpen ? 'opened' : 'closed',
    })
  }

  return (
    <div className="border-b-2 border-border">
      <button
        type="button"
        onClick={toggle}
        className="flex w-full items-center gap-4 py-4 text-left transition-colors hover:text-foreground aria-expanded:text-foreground text-muted-foreground"
        aria-expanded={open}
      >
        <span aria-hidden="true" className="relative grid size-5 shrink-0 place-items-center">
          <span className="absolute h-0.5 w-4 bg-current" />
          <span className={cn('absolute h-4 w-0.5 bg-current transition-transform duration-300', open && 'rotate-90')} />
        </span>
        <span className="text-lg font-bold in-[.document-page]:sm:text-2xl">{q}</span>
      </button>
      <div
        aria-hidden={!open}
        data-highlight-exclude={open ? undefined : ''}
        className={cn(
          'grid transition-[grid-template-rows,opacity] duration-300 ease-out motion-reduce:transition-none',
          open ? 'grid-rows-[1fr] opacity-100' : 'grid-rows-[0fr] opacity-0',
        )}
      >
        <div className="overflow-hidden">
          <p className="pb-6 pl-9 text-base in-[.document-page]:sm:text-xl leading-relaxed text-muted-foreground">
            {a}
          </p>
        </div>
      </div>
    </div>
  )
}

export function Faq({ showTitle = true }: { showTitle?: boolean } = {}) {
  return (
    <section>
      {showTitle && <h2 className="mb-4 text-3xl font-bold">FAQs</h2>}
      {FAQS.map(item => (
        <FaqItem key={item.id} {...item} />
      ))}
    </section>
  )
}
