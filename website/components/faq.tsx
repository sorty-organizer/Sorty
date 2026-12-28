'use client'

import { useState } from 'react'
import { Plus } from 'lucide-react'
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
    <div className="border-b border-border">
      <button
        type="button"
        onClick={toggle}
        className="flex w-full items-center justify-between gap-4 py-4 text-left hover:text-primary"
        aria-expanded={open}
      >
        <span className="text-lg font-semibold">{q}</span>
        <Plus
          className={cn(
            'size-5 shrink-0 text-primary transition-transform duration-300',
            open && 'rotate-45',
          )}
        />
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
          <p className="pr-6 pb-6 text-base leading-relaxed text-muted-foreground">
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
