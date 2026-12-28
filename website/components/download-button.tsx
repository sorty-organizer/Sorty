'use client'

import { Check, Copy, Download, Terminal, X } from 'lucide-react'
import type { AnchorHTMLAttributes, ReactNode } from 'react'
import { useEffect, useId, useRef, useState } from 'react'
import { cn } from '@/lib/utils'
import {
  trackDownloadClicked,
  trackDownloadNoticeViewed,
  trackTerminalCommandCopied,
  trackWebInteraction,
} from '@/lib/analytics'

const XATTR_COMMAND = 'sudo xattr -cr /Applications/Sorty.app'

type CopyFeedback = 'idle' | 'copied' | 'failed'

type DownloadButtonProps = Omit<
  AnchorHTMLAttributes<HTMLAnchorElement>,
  'children' | 'className' | 'href' | 'rel' | 'target'
> & {
  href: string
  children: ReactNode
  className?: string
  analyticsLocation: string
}

export function DownloadButton({
  href,
  children,
  className,
  analyticsLocation,
  onClick,
  ...props
}: DownloadButtonProps) {
  const [copyFeedback, setCopyFeedback] = useState<CopyFeedback>('idle')
  const copyFeedbackTimeout = useRef<number | null>(null)
  const modalPanelRef = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  const descriptionId = useId()

  function dismissDownloadNotice(source: 'backdrop' | 'close_button' | 'done_button' | 'escape_key') {
    modalPanelRef.current?.close()
    trackWebInteraction({
      action: 'download_notice_dismissed',
      component: 'download_notice',
      location: analyticsLocation,
      target: source,
      outcome: copyFeedback === 'copied' ? 'command_copied' : 'not_copied',
    })
  }

  useEffect(() => {
    return () => {
      if (copyFeedbackTimeout.current !== null) {
        window.clearTimeout(copyFeedbackTimeout.current)
      }
    }
  }, [])

  function showCopyFeedback(nextFeedback: CopyFeedback) {
    if (copyFeedbackTimeout.current !== null) {
      window.clearTimeout(copyFeedbackTimeout.current)
      copyFeedbackTimeout.current = null
    }

    setCopyFeedback(nextFeedback)

    copyFeedbackTimeout.current = window.setTimeout(
      () => {
        setCopyFeedback('idle')
        copyFeedbackTimeout.current = null
      },
      nextFeedback === 'failed' ? 2400 : 1700,
    )
  }

  async function writeClipboardText(text: string) {
    if (navigator.clipboard?.writeText && window.isSecureContext) {
      try {
        await navigator.clipboard.writeText(text)
        return
      } catch {
        // Fall through to the textarea path for browsers that expose the API
        // but reject it because of permissions or focus quirks.
      }
    }

    const textarea = document.createElement('textarea')
    textarea.value = text
    textarea.setAttribute('readonly', '')
    textarea.style.position = 'fixed'
    textarea.style.left = '-9999px'
    textarea.style.top = '0'
    const dialog = modalPanelRef.current
    if (!dialog?.open) throw new Error('Dialog closed')
    const trigger = document.activeElement
    dialog.appendChild(textarea)
    textarea.focus()
    textarea.select()
    textarea.setSelectionRange(0, textarea.value.length)
    try {
      if (!document.execCommand('copy')) throw new Error('Copy command failed')
    } finally {
      textarea.remove()
      if (trigger instanceof HTMLElement) trigger.focus({ preventScroll: true })
    }
  }

  async function copyCommand() {
    try {
      await writeClipboardText(XATTR_COMMAND)
      showCopyFeedback('copied')
      trackTerminalCommandCopied(analyticsLocation, 'succeeded')
      trackWebInteraction({
        action: 'terminal_command_copied',
        component: 'download_notice',
        location: analyticsLocation,
        target: 'quarantine_command',
        outcome: 'succeeded',
      })
    } catch {
      showCopyFeedback('failed')
      trackTerminalCommandCopied(analyticsLocation, 'failed')
      trackWebInteraction({
        action: 'terminal_command_copied',
        component: 'download_notice',
        location: analyticsLocation,
        target: 'quarantine_command',
        outcome: 'failed',
      })
    }
  }

  function showDownloadNotice() {
    if (copyFeedbackTimeout.current !== null) {
      window.clearTimeout(copyFeedbackTimeout.current)
      copyFeedbackTimeout.current = null
    }

    setCopyFeedback('idle')
    modalPanelRef.current?.showModal()
    trackDownloadClicked(analyticsLocation)
    trackDownloadNoticeViewed(analyticsLocation)
    trackWebInteraction({
      action: 'download_started',
      component: 'download_button',
      location: analyticsLocation,
      target: 'sorty_zip',
    })
  }

  const copySucceeded = copyFeedback === 'copied'
  const copyFailed = copyFeedback === 'failed'

  return (
    <>
      <a
        href={href}
        onClick={(event) => {
          onClick?.(event)

          if (!event.defaultPrevented) {
            showDownloadNotice()
          }
        }}
        className={cn('btn-download', className)}
        data-webmcp-download
        {...props}
      >
        {children}
      </a>
      <dialog
        ref={modalPanelRef}
        className="download-notice"
        aria-labelledby={titleId}
        aria-describedby={descriptionId}
        onCancel={event => {
          event.preventDefault()
          dismissDownloadNotice('escape_key')
        }}
        onClick={event => {
          if (event.target === event.currentTarget) dismissDownloadNotice('backdrop')
        }}
      >
        <div className="download-content">
          <div className="download-heading">
            <span className="download-badge"><Download size={24} aria-hidden /></span>
            <h2 id={titleId}>Download started</h2>
            <button type="button" aria-label="Dismiss download notice" onClick={() => dismissDownloadNotice('close_button')}>
              <X size={19} />
            </button>
          </div>
          <p id={descriptionId}>Open <strong>Sorty.zip</strong> and drag <strong>Sorty.app</strong> to Applications.</p>
          <div className="download-command" data-feedback={copyFeedback}>
            <div className="flex items-center gap-2">
              <Terminal size={17} aria-hidden />
              <strong>Only if macOS blocks Sorty</strong>
            </div>
            <div className="download-code">
              <code>{XATTR_COMMAND}</code>
              <button type="button" onClick={() => void copyCommand()} aria-label={copySucceeded ? 'Terminal command copied' : copyFailed ? 'Retry copying Terminal command' : 'Copy Terminal command'}>
                <span key={copyFeedback}>
                  {copySucceeded ? <Check size={15} /> : copyFailed ? <X size={15} /> : <Copy size={15} />}
                  {copySucceeded ? 'Copied' : copyFailed ? 'Retry' : 'Copy'}
                </span>
              </button>
            </div>
            <span className="sr-only" role="status">
              {copySucceeded ? 'Terminal command copied' : copyFailed ? 'Could not copy Terminal command' : ''}
            </span>
            <p>Paste into Terminal and press Return. Enter your Mac password (typing stays hidden), then open Sorty from Applications.</p>
            <p>This clears extended attributes on that copy of Sorty, including the quarantine flag.</p>
          </div>
          <button className="download-done" type="button" onClick={() => dismissDownloadNotice('done_button')}>Done</button>
        </div>
      </dialog>
    </>
  )
}
