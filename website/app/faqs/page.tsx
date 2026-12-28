import type { Metadata } from 'next'
import { Faq } from '@/components/faq'
import { FAQS } from '@/components/faq-data'
import { SiteFooter } from '@/components/site-footer'
import { SiteNav } from '@/components/site-nav'
import { SITE_URL } from '@/lib/site-metadata'

export const metadata: Metadata = {
  title: 'FAQs',
  description: 'Answers about organizing files, undoing changes, AI providers, privacy and running Sorty on your Mac.',
  alternates: { canonical: '/faqs/' },
}

export default function FaqPage() {
  const schema = {
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    url: SITE_URL + '/faqs/',
    mainEntity: FAQS.map(({ q, a }) => ({
      '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a },
    })),
  }
  return (
    <main className="document-page relative min-h-screen overflow-x-clip">
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(schema) }} />
      <SiteNav />
      <section className="mx-auto max-w-[832px] px-6 pt-12 pb-24 sm:px-8 sm:pt-20">
        <h1 className="mb-12 text-6xl leading-none font-bold sm:text-8xl">FAQs</h1>
        <div className="faq-page document-lead">
          <Faq showTitle={false} />
        </div>
      </section>
      <SiteFooter />
    </main>
  )
}
