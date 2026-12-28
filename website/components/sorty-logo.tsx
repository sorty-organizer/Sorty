import Image from 'next/image'
import { cn } from '@/lib/utils'
import { sitePath } from '@/lib/site-paths'

export function SortyLogo({
  className,
  showWordmark = true,
}: {
  className?: string
  showWordmark?: boolean
}) {
  return (
    <span className={cn('flex items-center gap-2.5 sm:gap-3', className)}>
      <Image
        src={sitePath('/sorty-icon-128.webp')}
        alt=""
        width={40}
        height={40}
        className="size-9 rounded-[11px] border-2 border-primary p-[2px] sm:size-10 sm:rounded-[12px]"
        loading="eager"
        fetchPriority="low"
      />
      {showWordmark && (
        <span className="text-xl sm:text-2xl font-bold tracking-tight">Sorty</span>
      )}
    </span>
  )
}
