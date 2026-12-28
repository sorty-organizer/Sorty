import Link from 'next/link'
import { MessageSquareText, NotebookText } from 'lucide-react'
import { SortyLogo } from '@/components/sorty-logo'
import { MacDownload } from '@/components/mac-download'
import { CURRENT_VERSION } from '@/lib/site-metadata'

export function SiteNav() {
  return (
    <header className="masthead">
      <Link href="/#top" className="flex items-start gap-2" data-analytics-action="navigation_opened" data-analytics-component="logo" data-analytics-location="navigation" data-analytics-target="home">
        <SortyLogo />
        <span className="version">v{CURRENT_VERSION}</span>
      </Link>
      <nav aria-label="Main">
        {[
          { label: 'FAQs', href: '/#faq', Icon: MessageSquareText },
          { label: 'Changelog', href: '/changelog/', Icon: NotebookText },
        ].map(({ label, href, Icon }) => (
          <Link key={href} href={href} data-analytics-action="navigation_opened" data-analytics-component="text_link" data-analytics-location="navigation" data-analytics-target={label}>
            <Icon size={20} strokeWidth={2.5} />{label}
          </Link>
        ))}
        <MacDownload location="navigation" />
      </nav>
    </header>
  )
}
