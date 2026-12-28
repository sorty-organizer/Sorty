import { ArrowDown } from 'lucide-react'
import { DownloadButton } from '@/components/download-button'
import { DOWNLOAD_URL } from '@/lib/site-metadata'

export function AppleMark() {
  return (
    <svg aria-hidden="true" width="1.14em" height="1.25em" viewBox="0 0 20 22" fill="currentColor">
      <path d="M14.8.4c.1 1.4-.5 2.8-1.3 3.7-.9 1-2.2 1.7-3.5 1.6-.2-1.3.5-2.8 1.3-3.6.9-1 2.3-1.7 3.5-1.7ZM18.8 7.6c-3.1 1.9-3.4 6.5.6 8.2-.5 1.6-1.5 3.2-2.6 4.5-1.9 2.5-3.6.6-6.1.6-2.4 0-4.2 2-6.1-.4C.7 15.8-.6 9.8 2.9 6.9c2.6-2.2 5.3-.6 7.3-.2 2.1-.5 5.7-2.7 8.6.9Z" />
    </svg>
  )
}

export function MacDownload({ location }: { location: string }) {
  return (
    <DownloadButton className="mac-download" id={location === 'hero' ? 'download' : undefined} href={DOWNLOAD_URL} analyticsLocation={location}>
      <span className="download-content">
        <AppleMark />
        <span>Download for Mac</span>
        <ArrowDown aria-hidden="true" size="1.33em" strokeWidth={2.2} />
      </span>
    </DownloadButton>
  )
}
