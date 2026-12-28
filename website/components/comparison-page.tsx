import Image from 'next/image'
import {
  ArrowRight,
  Check,
  CircleDotDashed,
  ExternalLink,
  Minus,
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
import { GuidePage } from '@/components/guide-page'
import { GuideRow } from '@/components/guide-row'

const RECOMMENDATIONS: {
  product: ComparisonProductId
  body: string
}[] = [
  {
    product: 'sorty',
    body: 'Sorty is the strongest fit when you want folders proposed by meaning, a complete plan before anything moves, local or cloud AI choice, and open-source code.',
  },
  {
    product: 'hazel',
    body: 'Hazel is a strong fit when you already know the exact conditions and actions you want, and those rules should run continuously.',
  },
  {
    product: 'folder-tidy',
    body: 'Folder Tidy suits on-demand tidying with built-in categories, custom predicates, a chosen destination, and historical undo.',
  },
  {
    product: 'sparkle',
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
    <GuidePage
      title="Compare"
      lead="How Sorty, Hazel, Folder Tidy, and Sparkle organize files on your Mac."
    >
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(structuredData) }}
      />
      <section aria-label="Compare features">
        <nav aria-label="Jump to an organizer" className="mb-10 grid grid-cols-4 gap-2">
          {COMPARISON_PRODUCTS.map(product => (
            <a key={product.id} href={`#${product.id}`} className="organizer-link flex flex-col items-center gap-3 text-center text-sm font-bold sm:text-xl">
              <Image src={sitePath(product.logo)} width={96} height={96} alt="" className="size-14 object-contain sm:size-20" />
              {product.name}
            </a>
          ))}
        </nav>
        {COMPARISON_ROWS.map((row, index) => (
          <GuideRow key={row.feature} title={row.feature} open={index === 0}>
            <p>{row.explanation}</p>
            <dl className="space-y-4">
              {COMPARISON_PRODUCTS.map(product => (
                <div key={product.id} className="grid gap-1 sm:grid-cols-[10rem_1fr]">
                  <dt className="flex items-baseline gap-2 font-bold text-foreground">
                    <StatusIcon cell={row.values[product.id]} />
                    {product.name}
                  </dt>
                  <dd>{row.values[product.id].text}</dd>
                </div>
              ))}
            </dl>
          </GuideRow>
        ))}
      </section>

      <section aria-labelledby="which-organizer-heading">
        <h2 id="which-organizer-heading" className="text-4xl font-bold">Which one fits?</h2>
        <div className="mt-8 space-y-9">
          {RECOMMENDATIONS.map(({ product: id, body }) => {
            const product = COMPARISON_PRODUCTS.find(item => item.id === id)!
            return (
              <article key={id} id={id} className="scroll-mt-32">
                <h3>
                  <a href={product.url} target="_blank" rel="noreferrer" className="group inline-flex items-center gap-3 text-2xl font-bold hover:text-primary">
                    <Image src={sitePath(product.logo)} alt="" width={40} height={40} />
                    {product.name}
                    <ExternalLink aria-hidden="true" className="size-4 motion-safe:transition-transform motion-safe:duration-300 motion-safe:group-hover:translate-x-0.5 motion-safe:group-hover:-translate-y-0.5 motion-safe:group-focus-visible:translate-x-0.5 motion-safe:group-focus-visible:-translate-y-0.5" />
                  </a>
                </h3>
                <p className="mt-2 text-xl leading-7 text-muted-foreground">{body}</p>
              </article>
            )
          })}
        </div>
      </section>

      <section>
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
              <ArrowRight className="size-4 motion-safe:transition-transform motion-safe:duration-300 motion-safe:group-hover:translate-x-1 motion-safe:group-focus-visible:translate-x-1" />
            </a>
          </div>
        </Reveal>
      </section>
    </GuidePage>
  )
}
