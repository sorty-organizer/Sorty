import Image from 'next/image'
import {
  ArrowRight,
  Check,
  CircleDotDashed,
  ExternalLink,
  Minus,
  Sparkles,
} from 'lucide-react'
import {
  COMPARISON_PRODUCTS,
  COMPARISON_ROWS,
  type ComparisonCell,
  type ComparisonProductId,
} from '@/lib/comparison-data'
import { MacDownload } from '@/components/mac-download'
import { SITE_URL } from '@/lib/site-metadata'
import { sitePath } from '@/lib/site-paths'
import { Reveal } from '@/components/reveal'
import { SiteFooter } from '@/components/site-footer'
import { SiteNav } from '@/components/site-nav'

const RECOMMENDATIONS: {
  product: ComparisonProductId
  title: string
  body: string
}[] = [
  {
    product: 'sorty',
    title: 'Choose Sorty for review-first AI organization',
    body: 'Sorty is the strongest fit when you want folders proposed by meaning, a complete plan before anything moves, local or cloud AI choice, and open-source code.',
  },
  {
    product: 'hazel',
    title: 'Choose Hazel for deep deterministic automation',
    body: 'Hazel is a strong fit when you already know the exact conditions and actions you want, and those rules should run continuously.',
  },
  {
    product: 'folder-tidy',
    title: 'Choose Folder Tidy for focused rule-based cleanup',
    body: 'Folder Tidy suits on-demand tidying with built-in categories, custom predicates, a chosen destination, and historical undo.',
  },
  {
    product: 'sparkle',
    title: 'Choose Sparkle for automatic AI cleanup',
    body: 'Sparkle suits people who want always-on folder organization, deduplication, storage cleanup, and a reversible workflow after setup.',
  },
]

function StatusIcon({ cell }: { cell: ComparisonCell }) {
  if (cell.status === 'strong') {
    return (
      <span
        className="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full bg-emerald-400/15 text-emerald-700 [@media(prefers-color-scheme:dark)]:text-emerald-300"
        aria-label="Supported"
      >
        <Check className="size-3.5" aria-hidden="true" />
      </span>
    )
  }

  if (cell.status === 'partial') {
    return (
      <span
        className="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full bg-amber-300/15 text-amber-800 [@media(prefers-color-scheme:dark)]:text-amber-300"
        aria-label="Partially supported or different workflow"
      >
        <CircleDotDashed className="size-3.5" aria-hidden="true" />
      </span>
    )
  }

  return (
    <span
      className="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full bg-secondary text-muted-foreground"
      aria-label="Not offered or not documented"
    >
      <Minus className="size-3.5" aria-hidden="true" />
    </span>
  )
}

export function ComparisonPage() {
  const pageUrl = `${SITE_URL}/compare/`
  const structuredData = {
    '@context': 'https://schema.org',
    '@graph': [
      {
        '@type': 'WebPage',
        '@id': `${pageUrl}#webpage`,
        url: pageUrl,
        name: 'Sorty vs Hazel vs Folder Tidy vs Sparkle',
        description:
          'A sourced comparison of Mac file organizers across AI, rules, preview, automation, undo, privacy, and source availability.',
        isPartOf: { '@id': `${SITE_URL}/#website` },
        about: { '@id': `${SITE_URL}/#app` },
        inLanguage: 'en-US',
        dateModified: '2026-08-10',
      },
      {
        '@type': 'BreadcrumbList',
        '@id': `${pageUrl}#breadcrumb`,
        itemListElement: [
          { '@type': 'ListItem', position: 1, name: 'Sorty', item: `${SITE_URL}/` },
          { '@type': 'ListItem', position: 2, name: 'Compare Mac file organizers', item: pageUrl },
        ],
      },
      {
        '@type': 'ItemList',
        '@id': `${pageUrl}#products`,
        name: 'Mac file organizers compared',
        numberOfItems: COMPARISON_PRODUCTS.length,
        itemListElement: COMPARISON_PRODUCTS.map((product, index) => ({
          '@type': 'ListItem',
          position: index + 1,
          item: {
            '@type': 'SoftwareApplication',
            name: product.name,
            url: product.url,
            operatingSystem: 'macOS',
            applicationCategory: 'UtilitiesApplication',
            description: product.shortDescription,
          },
        })),
      },
    ],
  }

  return (
    <main className="document-page relative min-h-screen overflow-x-clip">
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(structuredData) }}
      />
      <SiteNav />

      <header className="mx-auto max-w-6xl px-6 pt-12 pb-14 sm:px-8 sm:pt-20">
        <h1 className="max-w-5xl text-balance text-[clamp(2.5rem,7vw,5.5rem)] leading-[1.04] font-bold">
          Sorty vs Hazel, Folder Tidy, and Sparkle
        </h1>
        <p className="document-lead mt-6 max-w-3xl text-pretty text-xl leading-7 text-muted-foreground">
          See how four Mac organizers handle sorting, review, AI, and undo.
          Each comparison draws on the products’ official documentation.
        </p>
        <Reveal immediate animateOnEnter delay={400} className="mt-10 max-w-3xl">
          <h2 className="flex items-center gap-2 text-2xl font-bold">
            <Sparkles aria-hidden="true" className="document-icon size-6 text-primary" />
            Why Sorty stands out
          </h2>
          <p className="mt-3 text-lg leading-7 text-muted-foreground">
            Among these four apps, Sorty uniquely combines an AI-generated semantic plan,
            review before apply, local and cloud model choice, and complete GPL-licensed
            source code. Hazel is stronger for intricate fixed rules, Folder Tidy for a
            focused rule-based tidy, and Sparkle for automatic cleanup and deduplication.
          </p>
        </Reveal>
      </header>

      <section className="mx-auto max-w-6xl px-6 sm:px-8" aria-labelledby="comparison-table-heading">
        <Reveal>
          <h2 id="comparison-table-heading" className="text-3xl font-bold sm:text-4xl">
            Feature comparison
          </h2>
          <p className="mt-3 text-muted-foreground min-[1004px]:hidden">
            Scroll sideways to compare all four apps.
          </p>
          <div className="mt-6 overflow-x-auto border-y-2 border-border" tabIndex={0} role="region" aria-labelledby="comparison-table-heading">
            <table className="w-full min-w-[940px] table-fixed border-separate border-spacing-0 text-left">
              <caption className="sr-only">
                Sorty, Hazel, Folder Tidy, and Sparkle feature comparison
              </caption>
              <thead>
                <tr>
                  <th scope="col" className="sticky left-0 z-20 w-28 border-b border-border bg-background p-3 sm:w-48 sm:p-4 text-sm font-medium">
                    Capability
                  </th>
                  {COMPARISON_PRODUCTS.map((product) => (
                    <th
                      scope="col"
                      key={product.id}
                      className={`border-b border-border p-4 align-top ${
                        product.id === 'sorty' ? 'bg-primary/10' : 'bg-background'
                      }`}
                    >
                      <a
                        href={product.url}
                        target="_blank"
                        rel="noreferrer"
                        className="group inline-flex items-center gap-3 rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"
                      >
                        <Image
                          src={sitePath(product.logo)}
                          alt={product.logoAlt}
                          width={38}
                          height={38}
                          className="document-icon size-10 rounded-xl object-contain"
                        />
                        <span>
                          <span className="flex items-center gap-1.5 font-semibold">
                            {product.name}
                            <ExternalLink className="size-3 text-muted-foreground opacity-0 transition-opacity group-hover:opacity-100 group-focus-visible:opacity-100" />
                          </span>
                          {product.id === 'sorty' && (
                            <span className="mt-1 block text-xs font-medium text-primary">Review-first AI</span>
                          )}
                        </span>
                      </a>
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {COMPARISON_ROWS.map((row) => (
                  <tr key={row.feature} className="group/row transition-colors hover:bg-secondary/50">
                    <th
                      scope="row"
                      className="sticky left-0 z-10 [overflow-wrap:anywhere] border-b border-border bg-background p-3 sm:p-4 align-top group-last/row:border-b-0"
                    >
                      <span className="font-medium">{row.feature}</span>
                      <span className="mt-2 block text-xs font-normal leading-5 text-muted-foreground">
                        {row.explanation}
                      </span>
                    </th>
                    {COMPARISON_PRODUCTS.map((product) => {
                      const cell = row.values[product.id]
                      return (
                        <td
                          key={product.id}
                          className={`border-b border-border p-4 align-top text-sm leading-6 group-last/row:border-b-0 ${
                            product.id === 'sorty' ? 'bg-primary/[0.065]' : ''
                          }`}
                        >
                          <div className="flex gap-2.5">
                            <StatusIcon cell={cell} />
                            <span className={product.id === 'sorty' ? 'text-foreground' : 'text-muted-foreground'}>
                              {cell.text}
                            </span>
                          </div>
                        </td>
                      )
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Reveal>
      </section>

      <section className="mx-auto max-w-6xl px-6 py-16 sm:px-8" aria-labelledby="which-organizer-heading">
        <div>
          <Reveal>
            <p className="text-sm font-medium text-primary">Decision guide</p>
            <h2 id="which-organizer-heading" className="mt-3 text-balance text-3xl font-bold sm:text-4xl">
              Which Mac file organizer should you choose?
            </h2>
            <p className="mt-4 max-w-2xl text-lg text-pretty text-muted-foreground">
              There is no honest universal winner. Choose the workflow that matches how much
              automation and review you want.
            </p>
          </Reveal>

          <div className="mt-10 grid gap-x-12 gap-y-8 md:grid-cols-2">
            {RECOMMENDATIONS.map((recommendation, index) => {
              const product = COMPARISON_PRODUCTS.find((item) => item.id === recommendation.product)!
              return (
                <Reveal
                  key={recommendation.product}
                  delay={(index % 2) * 80}
                  className="group border-t-2 border-border pt-6"
                >
                  <div className="flex items-center gap-3">
                    <Image
                      src={sitePath(product.logo)}
                      alt=""
                      width={42}
                      height={42}
                      className="document-icon size-11 rounded-xl object-contain"
                      aria-hidden="true"
                    />
                    <h3 className="text-xl font-bold">{recommendation.title}</h3>
                  </div>
                  <p className="mt-4 text-lg leading-7 text-muted-foreground">
                    {recommendation.body}
                  </p>
                </Reveal>
              )
            })}
          </div>

        </div>
      </section>

      <section className="mx-auto max-w-6xl px-6 pb-24 sm:px-8">
        <Reveal className="border-t-2 border-border pt-10">
          <h2 className="text-4xl font-bold">Try Sorty</h2>
          <p className="mt-4 max-w-xl text-pretty text-lg text-muted-foreground">
            Sorty is free, open source, and available for Apple Silicon and Intel Macs running
            macOS 15 or later.
          </p>
          <div className="actions">
            <MacDownload location="compare" />
            <a href={sitePath('/#how-it-works')} className="group soft-button">
              See the workflow
              <ArrowRight className="size-4 transition-transform duration-300 group-hover:translate-x-1" />
            </a>
          </div>
        </Reveal>
      </section>

      <SiteFooter />
    </main>
  )
}
