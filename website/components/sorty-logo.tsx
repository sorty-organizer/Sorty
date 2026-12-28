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
    <span className={cn('flex items-center gap-2', className)}>
      <Image
        src={sitePath('/sorty-icon.webp')}
        alt=""
        width={28}
        height={28}
        className="size-9 sm:size-11"
        preload
      />
      {showWordmark && (
        <span className="text-xl sm:text-2xl font-bold tracking-tight">Sorty</span>
      )}
    </span>
  )
}
