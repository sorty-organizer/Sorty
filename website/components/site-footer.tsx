'use client'

import { useRef } from 'react'
import { Ellipsis, Heart, ShieldCheck, X } from 'lucide-react'
import { GITHUB_URL } from '@/lib/site-metadata'
import { GithubIcon } from '@/components/github-icon'
import { AnalyticsPreferencesButton } from '@/components/analytics-provider'
import { sitePath } from '@/lib/site-paths'

const SPONSOR_URL = 'https://github.com/sponsors/shirishpothi'

const COLUMNS = [
  {
    title: 'Product',
    links: [
      { label: 'Features', href: sitePath('/#features') },
      { label: 'Compare organizers', href: sitePath('/compare/') },
      { label: 'Pricing', href: sitePath('/#pricing') },
    ],
  },
  {
    title: 'Resources',
    links: [
      { label: 'Ask your AI', href: sitePath('/#ask-ai') },
      { label: 'Changelog', href: sitePath('/changelog/') },
      { label: 'Press kit', href: sitePath('/press/') },
      { label: 'FAQ', href: sitePath('/faqs/') },
    ],
  },
  {
    title: 'Project',
    links: [
      { label: 'Source code', href: GITHUB_URL },
      { label: 'Report an issue', href: `${GITHUB_URL}/issues` },
      { label: 'Donate', href: SPONSOR_URL },
    ],
  },
  {
    title: 'Legal',
    links: [
      { label: 'GPL v3 license', href: `${GITHUB_URL}/blob/main/LICENSE` },
      { label: 'Privacy policy', href: sitePath('/privacy-policy/') },
      { label: 'Terms', href: sitePath('/terms/') },
    ],
  },
]

const shortcuts = [
  { label: 'GitHub', href: GITHUB_URL, Icon: GithubIcon, action: 'source_opened', target: 'github' },
  { label: 'Donate', href: SPONSOR_URL, Icon: Heart, action: 'support_opened', target: 'github_sponsors' },
  { label: 'Privacy policy', href: sitePath('/privacy-policy/'), Icon: ShieldCheck, action: 'footer_link_opened', target: 'privacy' },
]

export function SiteFooter() {
  const menu = useRef<HTMLDivElement>(null)

  return (
    <footer id="footer" data-analytics-section="footer" className="site-footer">
      <nav aria-label="Footer" className="footer-icons">
        {shortcuts.map(({ label, href, Icon, action, target }) => (
          <a key={label} className="footer-icon" href={href} aria-label={label}
            target={href.startsWith('https:') ? '_blank' : undefined}
            rel="noreferrer" data-analytics-action={action} data-analytics-component="icon_link"
            data-analytics-location="footer" data-analytics-target={target}>
            <Icon className="size-5" aria-hidden="true" />
            <span aria-hidden="true">{label}</span>
          </a>
        ))}
        <button className="footer-icon" popoverTarget="footer-links" aria-label="More links">
          <Ellipsis className="size-6" aria-hidden="true" />
          <span aria-hidden="true">More links</span>
        </button>
        <div popover="auto" ref={menu} id="footer-links" className="footer-links"
          onClick={event => {
            if ((event.target as Element).closest('a,button')) menu.current?.hidePopover()
          }}>
          <button className="absolute right-3 top-3 grid size-8 place-items-center rounded-full hover:bg-secondary" aria-label="Close links"><X size={17} /></button>
          <div className="grid grid-cols-2 gap-5">
            {COLUMNS.map(({ title, links }) => (
              <div key={title}>
                <h3 className="mb-1 font-bold">{title}</h3>
                {links.map(({ label, href }) => (
                  <a key={label} href={href} className="block py-1" data-analytics-action="footer_link_opened"
                    data-analytics-component="text_link" data-analytics-location="footer" data-analytics-target={label}>
                    {label}
                  </a>
                ))}
              </div>
            ))}
          </div>
          <div className="mt-4 flex flex-wrap justify-between gap-2 border-t pt-4 text-xs">
            <p>© {new Date().getFullYear()} Sorty</p>
            <AnalyticsPreferencesButton />
          </div>
        </div>
      </nav>
      <div aria-hidden="true" className="footer-wordmark">Sorty</div>
    </footer>
  )
}
