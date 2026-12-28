'use client'

import { Check, ChevronDown, Copy, X } from 'lucide-react'
import { sitePath } from '@/lib/site-paths'
import type { AnchorHTMLAttributes, ReactNode } from 'react'
import { useEffect, useId, useRef, useState } from 'react'
import { flushSync } from 'react-dom'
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
  const [showHelp, setShowHelp] = useState(false)
  const [copyFeedback, setCopyFeedback] = useState<CopyFeedback>('idle')
  const copyFeedbackTimeout = useRef<number | null>(null)
  const modalPanelRef = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  const descriptionId = useId()
  const helpId = useId()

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

    // showModal measures immediately. Reset while hidden so reopening never animates a collapse.
    if (showHelp || copyFeedback !== 'idle') {
      flushSync(() => {
        setCopyFeedback('idle')
        setShowHelp(false)
      })
    }
    modalPanelRef.current?.showModal()
    if (modalPanelRef.current) modalPanelRef.current.scrollTop = 0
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
        <div className="install">
          <button type="button" className="panel-close" aria-label="Dismiss download notice" onClick={() => dismissDownloadNotice('close_button')}>
            <X size={19} />
          </button>
          <div className="install-art" aria-hidden="true">
            <img className="install-app" src={sitePath('/sorty-icon-288.webp')} alt="" width={96} height={96} loading="lazy" decoding="async" />
            <svg className="install-arrow" viewBox="0 0 88 42" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
              <path pathLength="1" d="M5 30Q36 -3 81 24" />
              <path d="m69 28 13-4-5-13" />
            </svg>
            <span className="install-folder">
              <img src={sitePath('/desktop/folder.svg')} alt="" width={96} height={96} loading="lazy" decoding="async" />
              <svg viewBox="0 0 48 48" fill="none" stroke="currentColor" strokeWidth="5" strokeLinecap="round">
                <path d="M21 6 40 39M27 6 8 39M5 31h21m8 0h9" />
              </svg>
            </span>
          </div>
          <h2 id={titleId}>Download started</h2>
          <p id={descriptionId}>Open <strong>Sorty.zip</strong> and drag <strong>Sorty.app</strong> into your <strong>Applications</strong> folder.</p>
          <button className="panel-action download-done" type="button" onClick={() => dismissDownloadNotice('done_button')}>
            <Check aria-hidden size={19} strokeWidth={2.8} /> Done
          </button>
          <button className="install-help" type="button" aria-expanded={showHelp} aria-controls={helpId} onClick={() => setShowHelp(!showHelp)}>
            Trouble opening Sorty? <ChevronDown size={17} aria-hidden />
          </button>
          <div className="install-details" id={helpId} inert={!showHelp}>
            <div className="download-command">
              <p>If macOS blocks Sorty, use this command only if you trust your download. It clears extended attributes, including quarantine, on the app in Applications.</p>
              <div className="download-code">
                <code>{XATTR_COMMAND}</code>
                <button type="button" data-feedback={copyFeedback} onClick={() => void copyCommand()}
                  aria-label={copySucceeded ? 'Terminal command copied' : copyFailed ? 'Retry copying Terminal command' : 'Copy Terminal command'}>
                  <span aria-hidden="true" data-state="idle"><Copy size={16} /> Copy</span>
                  <span aria-hidden="true" data-state="copied"><Check size={16} strokeWidth={2.5} /> Copied</span>
                  <span aria-hidden="true" data-state="failed"><X size={16} /> Retry</span>
                </button>
              </div>
              <span className="sr-only" role="status">
                {copySucceeded ? 'Terminal command copied' : copyFailed ? 'Could not copy Terminal command' : ''}
              </span>
              <p>Paste into Terminal and press Return. Enter your Mac password (typing stays hidden), then open Sorty from Applications.</p>
            </div>
          </div>
        </div>
      </dialog>
    </>
  )
}
