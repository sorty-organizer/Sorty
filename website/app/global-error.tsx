'use client'

import { useEffect } from 'react'
import './globals.css'
import './navigation.css'
import { trackWebInteraction } from '@/lib/analytics'
import { loadWebsiteReliability } from '@/lib/reliability-loader'

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string }
  reset: () => void
}) {
  useEffect(() => {
    void loadWebsiteReliability().then(({ captureWebsiteException }) =>
      captureWebsiteException(error, {
        surface: 'global_error_boundary',
        handled: true,
        cause: 'root_render_failed',
      }),
    )
  }, [error])

  return (
    <html lang="en" className="bg-background">
      <body className="document-page grid min-h-screen place-items-center bg-background px-6 font-sans text-foreground">
        <div className="max-w-md text-center">
          <h1 className="text-balance text-4xl font-bold sm:text-6xl">Sorty couldn&apos;t load.</h1>
          <p className="document-lead mt-4 text-lg text-muted-foreground">
            Try loading the site again.
          </p>
          <button
            type="button"
            onClick={() => {
              trackWebInteraction({
                action: 'error_retry_clicked',
                component: 'error_boundary',
                location: 'global_error',
                outcome: 'retrying',
              })
              reset()
            }}
            className="btn-download mx-auto mt-6"
          >
            Try again
          </button>
        </div>
      </body>
    </html>
  )
}
