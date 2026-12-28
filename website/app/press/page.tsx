import type { Metadata } from 'next'
import Image from 'next/image'
import {
  ArrowDownToLine,
  ArrowUpRight,
  MessageCircle,
} from 'lucide-react'
import { GithubIcon } from '@/components/github-icon'
import { PageStructuredData } from '@/components/page-structured-data'
import { Reveal } from '@/components/reveal'
import { PressGallery } from './press-gallery'
import { GuidePage } from '@/components/guide-page'
import { GuideRow } from '@/components/guide-row'
import { sitePath } from '@/lib/site-paths'
import {
  CURRENT_VERSION,
  GITHUB_URL,
  OG_IMAGE_PATH,
  SITE_URL,
} from '@/lib/site-metadata'

const PAGE_DESCRIPTION =
  'Download official Sorty app icons and product screenshots, and find key facts, descriptions, and press contact details.'

const SCREENSHOTS = [
  {
    src: '/sorty-app.webp',
    previewSrc: '/sorty-app-preview.webp',
    width: 1102,
    height: 754,
    title: 'Organization workspace',
    description: 'Sorty preparing an AI-generated organization plan.',
  },
  {
    src: '/sorty-apply.webp',
    previewSrc: '/sorty-apply-preview.webp',
    width: 1102,
    height: 754,
    title: 'Move preview',
    description: 'A reviewable plan showing proposed file moves before applying.',
  },
  {
    src: '/sorty-duplicates.webp',
    width: 1102,
    height: 754,
    title: 'Duplicate review',
    description: 'Sorty presenting duplicate files for a safe, informed decision.',
  },
  {
    src: '/sorty-health.webp',
    previewSrc: '/sorty-health-preview.webp',
    width: 1102,
    height: 754,
    title: 'Folder health',
    description: 'Folder health insights and organization recommendations.',
  },
  {
    src: '/sorty-settings.webp',
    previewSrc: '/sorty-settings-preview.webp',
    width: 1102,
    height: 754,
    title: 'AI provider settings',
    description: 'Private local and cloud AI provider configuration.',
  },
  {
    src: '/sorty-1.2.0-changelog.png',
    previewSrc: '/sorty-1.2.0-changelog-preview.webp',
    width: 1123,
    height: 896,
    title: 'Sorty 1.2.0 artwork',
    description: 'Release artwork for Sorty 1.2.0.',
  },
]

const FACTS = [
  ['Product', 'Sorty'],
  ['Category', 'Productivity / file management'],
  ['Platform', 'macOS 15 or later'],
  ['Current version', CURRENT_VERSION],
  ['Price', 'Free'],
  ['License', 'GNU GPL v3'],
  ['Source', 'Open source'],
  ['Technology', 'Native Swift and SwiftUI'],
]

export const metadata: Metadata = {
  title: 'Press kit',
  description: PAGE_DESCRIPTION,
  alternates: {
    canonical: '/press',
  },
  openGraph: {
    type: 'website',
    title: 'Sorty press kit — Logos, screenshots, and facts',
    description: PAGE_DESCRIPTION,
    url: `${SITE_URL}/press/`,
    images: [
      {
        url: OG_IMAGE_PATH,
        width: 1102,
        height: 754,
        alt: 'The Sorty app showing an AI-generated organization plan.',
      },
    ],
  },
  twitter: {
    card: 'summary_large_image',
    title: 'Sorty press kit — Logos, screenshots, and facts',
    description: PAGE_DESCRIPTION,
    images: [OG_IMAGE_PATH],
  },
}

const artwork = [
  { name: 'App icon', preview: '/sorty-icon-288.webp', files: ['Sorty.png', 'Sorty.icns'] },
  { name: 'Mascot', preview: '/sorty-mascot-288.webp', files: ['SortyMascot.png'] },
]

export default function PressPage() {
  return (
    <GuidePage title="Press kit" lead="Icons, screenshots, and facts for stories about Sorty.">
      <PageStructuredData
        name="Sorty press kit"
        description={PAGE_DESCRIPTION}
        path="/press"
        breadcrumbs={[
          { name: 'Sorty', path: '/' },
          { name: 'Press kit', path: '/press' },
        ]}
      />
      <section aria-label="Download artwork">
        <div className="grid grid-cols-2 gap-3">
          {artwork.map(({ name, preview, files }) => (
            <div key={name} className="press-art flex flex-col items-center">
              <Image src={sitePath(preview)} alt="" width={144} height={144} className="mb-4 size-24 object-contain sm:size-36" />
              <h2 className="text-xl font-bold sm:text-3xl">{name}</h2>
              <div className="mt-2 flex flex-wrap justify-center gap-x-3">
                {files.map(file => {
                  const format = file.split('.').pop()?.toUpperCase()
                  return (
                    <a
                      key={file}
                      href={sitePath('/' + file)}
                      download
                      aria-label={`Download ${name} as ${format}`}
                      className="asset-download inline-flex items-center gap-1 py-2 text-sm font-semibold text-muted-foreground hover:text-foreground sm:text-lg"
                      data-analytics-action="press_asset_downloaded"
                      data-analytics-component="download_link"
                      data-analytics-location="press"
                      data-analytics-target={file}
                    >
                      <ArrowDownToLine aria-hidden="true" className="size-4 shrink-0" />{format}
                    </a>
                  )
                })}
              </div>
            </div>
          ))}
        </div>
        <p className="mt-9 text-lg leading-7 text-muted-foreground">
          Keep the artwork unaltered except for proportional resizing. Please avoid
          suggesting an endorsement or partnership.{' '}
          <a className="inline-flex items-center gap-1 font-semibold text-foreground hover:text-primary" href={`${GITHUB_URL}/tree/main/Assets`}>
            Source assets <ArrowUpRight aria-hidden="true" className="action-arrow size-4" />
          </a>
        </p>
      </section>
      <section aria-labelledby="screenshots-heading">
        <h2 id="screenshots-heading" className="text-4xl font-bold">Screenshots</h2>
        <PressGallery images={SCREENSHOTS} />
      </section>

      <section aria-label="About Sorty">
        <GuideRow title="About Sorty">
          <p>
            Sorty is a free, open-source Mac app that uses AI to organize folders.
            It understands file content and context, proposes a plan, and lets you
            preview every move before anything changes. Sorty supports on-device
            and cloud AI, and lets you undo an organization.
          </p>
        </GuideRow>
        <GuideRow title="Key facts">
          <dl className="divide-y divide-border">
            {FACTS.map(([term, value]) => (
              <div key={term} className="flex justify-between gap-6 py-3">
                <dt>{term}</dt>
                <dd className="text-right font-medium text-foreground">{value}</dd>
              </div>
            ))}
          </dl>
        </GuideRow>
      </section>

      <Reveal>
        <section aria-labelledby="press-contact-heading">
          <h2 id="press-contact-heading" className="text-4xl font-bold">
            Need something else?
          </h2>
          <p className="mt-3 max-w-xl text-lg text-pretty leading-relaxed text-muted-foreground">
            For interviews, additional formats, fact-checking, or other
            press requests, contact the developer directly.
          </p>
          <div className="actions">
            <a
              href="mailto:shirish.pothi.27@gmail.com"
              className="btn-download"
            >
              <MessageCircle className="size-4" />
              Contact the developer
              <ArrowUpRight aria-hidden="true" className="action-arrow size-3.5" />
            </a>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noreferrer"
              className="soft-button"
            >
              <GithubIcon className="size-4" />
              View source
              <ArrowUpRight aria-hidden="true" className="action-arrow size-3.5" />
            </a>
          </div>
          <p className="mt-6 text-base text-muted-foreground">
            When publishing, please credit “Sorty” and link to{' '}
            <a
              href={sitePath('/')}
              className="underline underline-offset-4 hover:text-foreground"
            >
              the official website
            </a>
            .
          </p>
        </section>
      </Reveal>
    </GuidePage>
  )
}
