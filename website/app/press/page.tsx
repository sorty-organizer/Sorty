import type { Metadata } from 'next'
import Image from 'next/image'
import {
  ArrowDownToLine,
  ArrowUpRight,
  Images,
  MessageCircle,
} from 'lucide-react'
import { GithubIcon } from '@/components/github-icon'
import { PageStructuredData } from '@/components/page-structured-data'
import { Reveal } from '@/components/reveal'
import { SiteFooter } from '@/components/site-footer'
import { SiteNav } from '@/components/site-nav'
import { sitePath } from '@/lib/site-paths'
import {
  CURRENT_VERSION,
  GITHUB_URL,
  OG_IMAGE_PATH,
  SITE_URL,
} from '@/lib/site-metadata'

const PAGE_DESCRIPTION =
  'Download official Sorty app icons and product screenshots, and find key facts, descriptions, and press contact details.'

const RAW_ASSET_URL =
  'https://raw.githubusercontent.com/sorty-organizer/Sorty/main/Assets'
const MASCOT_ASSET_URL =
  'https://raw.githubusercontent.com/sorty-organizer/Sorty/main/Resources/Assets.xcassets/SortyMascot.imageset/SortyMascot.png'

const SCREENSHOTS = [
  {
    src: '/sorty-app.webp',
    width: 1102,
    height: 754,
    title: 'Organization workspace',
    description: 'Sorty preparing an AI-generated organization plan.',
  },
  {
    src: '/sorty-apply.webp',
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
    width: 1102,
    height: 754,
    title: 'Folder health',
    description: 'Folder health insights and organization recommendations.',
  },
  {
    src: '/sorty-settings.webp',
    width: 1102,
    height: 754,
    title: 'AI provider settings',
    description: 'Private local and cloud AI provider configuration.',
  },
  {
    src: '/sorty-1.2.0-changelog.png',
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

function DownloadLink({ href, label }: { href: string; label: string }) {
  return (
    <a
      href={href}
      download
      className="asset-download inline-flex items-center gap-2 rounded-xl bg-secondary px-4 py-3 font-semibold transition-colors hover:text-primary"
      data-analytics-action="press_asset_downloaded"
      data-analytics-component="download_link"
      data-analytics-location="press"
      data-analytics-target={label}
    >
      <ArrowDownToLine className="size-4" />
      {label}
    </a>
  )
}

export default function PressPage() {
  return (
    <main className="document-page relative min-h-screen overflow-x-clip">
      <PageStructuredData
        name="Sorty press kit"
        description={PAGE_DESCRIPTION}
        path="/press"
        breadcrumbs={[
          { name: 'Sorty', path: '/' },
          { name: 'Press kit', path: '/press' },
        ]}
      />
      <SiteNav />

      <header className="mx-auto max-w-5xl px-6 pt-12 pb-12 sm:px-8 sm:pt-20">
        <h1 className="text-6xl leading-none font-bold sm:text-8xl">Press kit</h1>
        <p className="document-lead mt-4 max-w-2xl text-pretty text-xl leading-7 text-muted-foreground">
          Official app artwork, product screenshots, descriptions, and key
          facts for journalists, creators, and community partners.
        </p>
      </header>

      <section className="px-6 pb-24 sm:px-8">
        <div className="mx-auto max-w-[960px] space-y-16">
          <Reveal immediate animateOnEnter delay={400}>
            <div className="grid items-center gap-8 border-y-2 border-border py-10 md:grid-cols-[14rem_1fr]">
              <div className="flex justify-center">
                <Image
                  src={sitePath('/sorty-icon.webp')}
                  alt="Sorty app icon"
                  width={512}
                  height={512}
                  className="document-icon size-36 object-contain sm:size-48"
                  priority
                />
              </div>
              <div>
                <p className="text-base font-semibold text-primary">
                  App icon
                </p>
                <h2 className="mt-3 text-3xl font-bold">
                  The official Sorty mark
                </h2>
                <p className="mt-4 max-w-xl leading-relaxed text-muted-foreground">
                  Use the release icon for editorial coverage. Keep it unaltered
                  apart from proportional resizing, and do not use it in a way
                  that suggests endorsement or an official partnership.
                </p>
                <div className="mt-7 flex flex-wrap gap-3">
                  <DownloadLink
                    href={`${RAW_ASSET_URL}/AppIcon/AppIcon-Release.png`}
                    label="PNG · 1024 px"
                  />
                  <DownloadLink
                    href={`${RAW_ASSET_URL}/AppIcon/AppIcon-Release.icns`}
                    label="ICNS · macOS"
                  />
                  <DownloadLink
                    href={MASCOT_ASSET_URL}
                    label="Mascot PNG · 1024 px"
                  />
                </div>
                <a
                  href={`${GITHUB_URL}/tree/main/Assets`}
                  target="_blank"
                  rel="noreferrer"
                  className="mt-5 inline-flex items-center gap-1.5 text-sm text-muted-foreground underline-offset-4 transition-colors hover:text-foreground hover:underline"
                >
                  Browse every source asset
                  <ArrowUpRight className="size-3.5" />
                </a>
              </div>
            </div>
          </Reveal>

          <section aria-labelledby="screenshots-heading">
            <Reveal className="flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
              <div>
                <span className="inline-flex items-center gap-2 text-sm font-medium text-primary">
                  <Images className="size-4" />
                  Product imagery
                </span>
                <h2 id="screenshots-heading" className="mt-3 text-3xl font-bold sm:text-4xl">
                  Screenshots
                </h2>
                <p className="mt-3 max-w-2xl text-muted-foreground">
                  High-resolution product views and current release artwork.
                  Select any image to open the original, or use its download
                  link.
                </p>
              </div>
            </Reveal>

            <div className="mt-8 grid gap-6 md:grid-cols-2">
              {SCREENSHOTS.map((screenshot, index) => {
                const src = sitePath(screenshot.src)

                return (
                  <Reveal
                    key={screenshot.src}
                    delay={(index % 2) * 70}
                    className={index === 0 ? 'md:col-span-2' : undefined}
                  >
                    <article className="group">
                      <a
                        href={src}
                        target="_blank"
                        rel="noreferrer"
                        className="block overflow-hidden rounded-2xl bg-secondary"
                        aria-label={`Open full-size ${screenshot.title} screenshot`}
                      >
                        <Image
                          src={src}
                          alt={screenshot.description}
                          width={screenshot.width}
                          height={screenshot.height}
                          className="h-auto w-full motion-safe:transition-transform motion-safe:duration-500 motion-safe:hover:scale-[1.025] motion-safe:group-focus-within:scale-[1.025]"
                        />
                      </a>
                      <div className="flex items-start justify-between gap-4 py-4">
                        <div>
                          <h3 className="text-xl font-bold">{screenshot.title}</h3>
                          <p className="mt-1 leading-relaxed text-muted-foreground">
                            {screenshot.description}
                          </p>
                        </div>
                        <a
                          href={src}
                          download
                          className="asset-download flex size-11 shrink-0 items-center justify-center rounded-xl bg-secondary transition-colors hover:text-primary"
                          aria-label={`Download ${screenshot.title} screenshot`}
                          data-analytics-action="press_asset_downloaded"
                          data-analytics-component="icon_link"
                          data-analytics-location="press"
                          data-analytics-target={screenshot.title}
                        >
                          <ArrowDownToLine className="size-4" />
                        </a>
                      </div>
                    </article>
                  </Reveal>
                )
              })}
            </div>
          </section>

          <section className="grid gap-10 md:grid-cols-2" aria-label="About Sorty">
            <Reveal>
              <div className="border-t-2 border-border pt-6">
                <p className="text-base font-semibold text-primary">
                  Boilerplate
                </p>
                <h2 className="mt-3 text-2xl font-bold">
                  About Sorty
                </h2>
                <p className="mt-5 text-lg leading-7 text-muted-foreground">
                  Sorty is a free, open-source Mac app that uses AI to organize
                  folders. It understands file content and context, proposes a
                  clear organization plan, and lets people preview every move
                  before anything changes. Sorty supports private on-device AI
                  as well as popular cloud providers, and is designed around
                  user control, undo, and transparency.
                </p>
              </div>
            </Reveal>

            <Reveal delay={70}>
              <div className="border-t-2 border-border pt-6">
                <p className="text-base font-semibold text-primary">
                  At a glance
                </p>
                <h2 className="mt-3 text-2xl font-bold">
                  Key facts
                </h2>
                <dl className="mt-5 divide-y divide-border">
                  {FACTS.map(([term, value]) => (
                    <div key={term} className="flex items-start justify-between gap-6 py-3 first:pt-0 last:pb-0">
                      <dt className="text-sm text-muted-foreground">{term}</dt>
                      <dd className="text-right text-sm font-medium">{value}</dd>
                    </div>
                  ))}
                </dl>
              </div>
            </Reveal>
          </section>

          <Reveal>
            <section className="border-t-2 border-border pt-10" aria-labelledby="press-contact-heading">
              <h2 id="press-contact-heading" className="mt-4 text-3xl font-bold">
                Need something else?
              </h2>
              <p className="mt-3 max-w-xl text-lg text-pretty leading-relaxed text-muted-foreground">
                For interviews, additional formats, fact-checking, or other
                press requests, contact the developer directly.
              </p>
              <div className="actions flex-wrap gap-3">
                <a
                  href="mailto:shirish.pothi.27@gmail.com"
                  className="group btn-download"
                >
                  <MessageCircle className="size-4 transition-transform duration-200 ease-out group-hover:scale-110" />
                  Contact the developer
                  <ArrowUpRight className="size-3.5 transition-transform duration-200 ease-out group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
                </a>
                <a
                  href={GITHUB_URL}
                  target="_blank"
                  rel="noreferrer"
                  className="group soft-button"
                >
                  <GithubIcon className="size-4 transition-transform duration-200 ease-out group-hover:scale-110" />
                  View source
                  <ArrowUpRight className="size-3.5 transition-transform duration-200 ease-out group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
                </a>
              </div>
              <p className="mt-6 text-xs text-muted-foreground">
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
        </div>
      </section>

      <SiteFooter />
    </main>
  )
}
