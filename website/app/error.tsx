'use client'

import { useEffect } from 'react'
import { trackWebInteraction } from '@/lib/analytics'
import { loadWebsiteReliability } from '@/lib/reliability-loader'

export default function ErrorPage({
  error,
  reset,
}: {
  error: Error & { digest?: string }
  reset: () => void
}) {
  useEffect(() => {
    void loadWebsiteReliability().then(({ captureWebsiteException }) =>
      captureWebsiteException(error, {
        surface: 'route_error_boundary',
        handled: true,
        cause: 'render_failed',
      }),
    )
  }, [error])

  return (
    <main className="document-page grid min-h-screen place-items-center px-6 text-center">
      <div className="max-w-xl">
        <p className="text-sm font-medium text-primary">Something went wrong</p>
        <h1 className="mt-3 text-balance text-4xl font-bold sm:text-6xl">
          Sorty&apos;s site couldn&apos;t finish loading.
        </h1>
        <p className="document-lead mt-4 text-lg leading-relaxed text-muted-foreground">
          You can try this page again. The report contains technical context
          only, without form text, query strings, or personal data.
        </p>
        <button
          type="button"
          onClick={() => {
            trackWebInteraction({
              action: 'error_retry_clicked',
              component: 'error_boundary',
              location: 'route_error',
              outcome: 'retrying',
            })
            reset()
          }}
          className="btn-download mx-auto mt-6"
        >
          Try again
        </button>
      </div>
    </main>
  )
}
