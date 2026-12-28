'use client'

import { useRef, useState } from 'react'
import { ArrowDownToLine, ArrowLeft, ArrowRight, Expand, X } from 'lucide-react'
import { Reveal } from '@/components/reveal'
import { sitePath } from '@/lib/site-paths'

type Screenshot = {
  src: string
  previewSrc?: string
  title: string
  description: string
  width: number
  height: number
}

function DownloadImage({ image }: { image: Screenshot }) {
  return (
    <a href={sitePath(image.src)} download className="asset-download"
      aria-label={`Download ${image.title} screenshot`}
      data-analytics-action="press_asset_downloaded" data-analytics-component="icon_link"
      data-analytics-location="press" data-analytics-target={image.title}>
      <ArrowDownToLine aria-hidden className="action-arrow arrow-down" size={19} />
    </a>
  )
}

export function PressGallery({ images }: { images: Screenshot[] }) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [{ index, direction }, setSlide] = useState({ index: 0, direction: 0 })
  const current = images[index]
  function move(delta: number) {
    setSlide(previous => ({
      index: (previous.index + delta + images.length) % images.length,
      direction: delta,
    }))
  }

  return (
    <>
      <div className="press-gallery">
        {images.map((image, position) => (
          <Reveal key={image.src} delay={(position % 2) * 70}>
            <a className="gallery-thumbnail" href={sitePath(image.src)} target="_blank" rel="noreferrer"
              aria-haspopup="dialog" aria-label={`Preview ${image.title}`}
              onClick={event => {
                if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
                event.preventDefault()
                setSlide({ index: position, direction: 0 })
                dialog.current?.showModal()
              }}>
              <img src={sitePath(image.previewSrc ?? image.src)} alt={image.description} width={image.width} height={image.height} loading="lazy" decoding="async" />
              <Expand size={20} aria-hidden />
            </a>
            <div className="gallery-label">
              <h3>{image.title}</h3>
              <DownloadImage image={image} />
            </div>
            <p className="text-muted-foreground">{image.description}</p>
          </Reveal>
        ))}
      </div>
      <dialog ref={dialog} aria-label="Sorty screenshots" className="gallery-viewer"
        onClick={event => {
          if (event.currentTarget === event.target) event.currentTarget.close()
        }}
        onKeyDown={event => {
          if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return
          event.preventDefault()
          move(event.key === 'ArrowRight' ? 1 : -1)
        }}>
        <div>
          <div className="gallery-label">
            <h3 aria-live="polite">{current.title}</h3>
            <button type="button" className="panel-close" aria-label="Close preview" onClick={() => dialog.current?.close()}>
              <X size={19} />
            </button>
          </div>
          <a className="gallery-full" data-direction={direction} href={sitePath(current.src)} target="_blank" rel="noreferrer" aria-label="Open full-size image">
            <img key={current.src} src={sitePath(current.previewSrc ?? current.src)} alt={current.description} width={current.width} height={current.height} loading="lazy" decoding="async" />
          </a>
          <div className="gallery-controls">
            <button type="button" aria-label="Previous screenshot" onClick={() => move(-1)}><ArrowLeft size={19} /></button>
            <span>{index + 1} / {images.length}</span>
            <button type="button" aria-label="Next screenshot" onClick={() => move(1)}><ArrowRight size={19} /></button>
            <DownloadImage image={current} />
          </div>
        </div>
      </dialog>
    </>
  )
}
