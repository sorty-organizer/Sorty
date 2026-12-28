import type { ReactNode } from 'react'

export function GuideRow({ title, children, open = false }: {
  title: string
  children: ReactNode
  open?: boolean
}) {
  return (
    <details open={open} className="group/row border-b-2 border-border">
      <summary className="flex list-none items-center gap-4 py-[17px] text-xl font-bold text-muted-foreground transition-colors group-open/row:text-foreground hover:text-foreground sm:text-2xl">
        <span aria-hidden="true" className="relative grid size-[22px] shrink-0 place-items-center">
          <span className="absolute h-0.5 w-4 bg-current" />
          <span className="absolute h-4 w-0.5 bg-current transition-transform duration-300 group-open/row:rotate-90" />
        </span>
        {title}
      </summary>
      <div className="space-y-4 pb-6 text-lg leading-7 text-muted-foreground sm:pl-[38px] sm:text-xl">
        {children}
      </div>
    </details>
  )
}
