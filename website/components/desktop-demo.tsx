'use client'

import Image from 'next/image'
import { useEffect, useRef, useState, type PointerEvent } from 'react'
import {
  BatteryFull, ChevronLeft, ChevronRight, CircleArrowDown, Clock, File, ImageIcon,
  LayoutGrid, List, Monitor, MousePointer2, Search, Trash2, Wifi, X,
} from 'lucide-react'
import { AppleMark } from './mac-download'
import { CURRENT_VERSION } from '@/lib/site-metadata'
import { DemoDock, type DockItem } from './demo-dock'
import { sitePath } from '@/lib/site-paths'
import styles from './desktop.module.css'

const samples = [
  { name: 'IMG_0842.jpg', group: 'Photos', image: 'sierra.webp', position: 'left' },
  { name: 'Invoice.pdf', group: 'Finance', text: 'Invoice 0842\n\nDesign services     $950\nPhotography        $450\n\nTotal due          $1,400' },
  { name: 'Trip notes.txt', group: 'Documents', text: 'Sierra trip\n\nPack the tripod and extra batteries. Meet at the trailhead before sunrise.' },
  { name: 'Screen Shot.png', group: 'Photos', image: 'sorty-app-768.webp' },
  { name: 'Budget.xlsx', group: 'Finance', text: 'Trip budget\n\nTrain tickets    $145\nHotel            $320\nMeals            $120' },
  { name: 'Brief.pdf', group: 'Documents', text: 'Project brief\n\nA collection of photographs of the Sierra Nevada at first light. Deliver six landscape images for print.' },
  { name: 'Sunrise.jpg', group: 'Photos', image: 'sierra.webp', position: 'right' },
  { name: 'Expenses.xlsx', group: 'Finance', text: 'Expenses\n\nFilm       $44\nPrints     $65\nFrames     $90' },
  { name: 'Ideas.txt', group: 'Documents', text: 'Exhibition ideas\n\nFirst light\nAbove the clouds\nMountain shadows' },
  { name: 'Wallpaper.jpg', group: 'Photos', image: 'hero-local-background.webp' },
]
type Sample = typeof samples[number]
const folders = [...new Set(samples.map(file => file.group))]
const sidebar = [
  { label: 'Recents', Icon: Clock }, { label: 'Desktop', Icon: Monitor },
  { label: 'Documents', Icon: File }, { label: 'Downloads', Icon: CircleArrowDown },
  { label: 'Pictures', Icon: ImageIcon },
]
const folderIcon = sitePath('/desktop/folder.svg')
const sortyIcon = sitePath('/sorty-icon.webp')

function Thumbnail({ file }: { file: Sample }) {
  if (file.image) return (
    <span className={styles.photo} style={{
      backgroundImage: `url(${sitePath('/' + file.image)})`,
      backgroundPosition: file.position ?? 'center',
      backgroundSize: file.position ? '230% auto' : 'cover',
    }} />
  )
  return <span className={styles.paper} data-ext={file.name.split('.')[1]} />
}

function CalendarView({ date }: { date: Date }) {
  const year = date.getFullYear()
  const month = date.getMonth()
  return <div className={styles.month}>
    <b>{date.toLocaleDateString('en-US', { month: 'long', year: 'numeric' })}</b>
    {['Sun','Mon','Tue','Wed','Thu','Fri','Sat'].map(day => <strong key={day}>{day}</strong>)}
    {Array.from({ length: new Date(year, month + 1, 0).getDate() }, (_, index) => (
      <span key={index} style={index ? undefined : { gridColumnStart: new Date(year, month, 1).getDay() + 1 }}
        data-today={date.getDate() === index + 1}>{index + 1}</span>
    ))}
  </div>
}

export function DesktopDemo() {
  const [date, setDate] = useState<Date | null>(null)
  const [menu, setMenu] = useState<string>()
  const [app, setApp] = useState<DockItem>('Finder')
  const [hidden, setHidden] = useState(false)
  const [expanded, setExpanded] = useState(false)
  const [list, setList] = useState(false)
  const [sorted, setSorted] = useState(false)
  const [place, setPlace] = useState('Downloads')
  const [preview, setPreview] = useState<Sample>()
  const [query, setQuery] = useState<string>()
  const [note, setNote] = useState('Try Sorty\n\nOpen Downloads, click Sorty in the Dock and review the suggested folders. You can undo the changes at any time.')
  const [position, setPosition] = useState({ x: 0, y: 0 })
  const drag = useRef<{ x: number; y: number } | null>(null)
  const frame = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const update = () => setDate(new Date())
    update()
    const timer = window.setInterval(update, 30000)
    return () => window.clearInterval(timer)
  }, [])

  function open(target: DockItem) {
    setMenu(undefined)
    setHidden(false)
    setPreview(undefined)
    setQuery(undefined)
    if (target === 'Downloads') setPlace('Downloads')
    setApp(target === 'Downloads' ? 'Finder' : target)
  }

  function navigate(destination: string) {
    open('Finder')
    setPlace(destination)
  }

  function startDrag(event: PointerEvent) {
    if (expanded || (event.target as Element).closest('button, input')) return
    event.currentTarget.setPointerCapture(event.pointerId)
    drag.current = { x: event.clientX - position.x, y: event.clientY - position.y }
  }

  function move(event: PointerEvent) {
    const node = frame.current
    if (!node || !drag.current || !event.currentTarget.hasPointerCapture(event.pointerId)) return
    const limit = (n: number, max: number) => Math.min(max, Math.max(-max, n))
    setPosition({
      x: limit(event.clientX - drag.current.x, node.offsetLeft),
      y: limit(event.clientY - drag.current.y, node.offsetTop * .54),
    })
  }

  const inFinder = app === 'Finder'
  const isFolder = folders.includes(place)
  const showFolders = inFinder && place === 'Downloads' && sorted && !query
  const files = samples.filter(file => {
    if (query && !file.name.toLowerCase().includes(query.toLowerCase())) return false
    if (app === 'Trash') return false
    if (app === 'Photos' || place === 'Pictures') return !!file.image
    if (place === 'Desktop') return file.name === 'Screen Shot.png'
    return !isFolder || file.group === place
  })
  const title = preview?.name ?? (inFinder ? place : app)
  function switchView(asList: boolean) {
    open('Finder')
    setList(asList)
  }

  const appLabel = hidden || app === 'Trash' ? 'Finder' : app
  const menus = [
    { title: 'Apple', commands: [
      { label: 'About Sorty ' + CURRENT_VERSION, run: () => document.getElementById('features')?.scrollIntoView() },
      { label: 'Show Desktop', run: () => setHidden(true) },
    ] },
    { title: appLabel, commands: [
      { label: 'Open ' + appLabel, run: () => open(appLabel) },
      { label: 'Hide ' + appLabel, run: () => setHidden(true) },
    ] },
    { title: 'File', commands: [
      { label: 'Organize Downloads…', run: () => open('Sorty') },
      { label: 'Close Window', run: () => setHidden(true) },
    ] },
    { title: 'View', commands: [
      { label: 'as Icons', run: () => switchView(false) },
      { label: 'as List', run: () => switchView(true) },
    ] },
    { title: 'Go', commands: sidebar.map(({ label }) => ({ label, run: () => navigate(label) })) },
    { title: 'Window', commands: [
      { label: hidden ? 'Restore' : 'Minimize', run: () => setHidden(!hidden) },
      { label: 'Zoom', run: () => { setHidden(false); setExpanded(!expanded) } },
    ] },
    { title: 'Help', commands: [
      { label: 'Sorty Help', run: () => document.getElementById('faq')?.scrollIntoView() },
      { label: 'Demo instructions', run: () => open('Notes') },
    ] },
  ]
  const count = showFolders ? folders.length : files.length

  return (
    <div id="how-it-works" className={styles.demo}>
      <div className={styles.desktop} role="group" aria-label="Interactive Mac desktop with sample files"
        style={{ backgroundImage: `url(${sitePath('/sierra.webp')})` }}
        onKeyDown={event => {
          if (event.key !== 'Escape') return
          if (menu) setMenu(undefined)
          else if (preview) setPreview(undefined)
          else if (query !== undefined) setQuery(undefined)
          else if (expanded) setExpanded(false)
          else navigate('Downloads')
        }}>
        <div className={styles.menu} onBlur={event => {
          if (!event.currentTarget.contains(event.relatedTarget)) setMenu(undefined)
        }}>
          {menus.map(({ title: name, commands }) => (
            <div key={name} onPointerEnter={event => {
              if (menu && event.pointerType === 'mouse') setMenu(name)
            }}>
              <button aria-label={name + ' menu'} aria-expanded={menu === name}
                onClick={e => { e.currentTarget.focus({ preventScroll: true }); setMenu(menu === name ? undefined : name) }}>
                {name === 'Apple' ? <AppleMark /> : name}
              </button>
              {menu === name && <div className={styles.dropdown}>
                {commands.map(command => (
                  <button key={command.label} onClick={() => { setMenu(undefined); command.run() }}>{command.label}</button>
                ))}
              </div>}
            </div>
          ))}
          <i /><BatteryFull /><Wifi />
          <button aria-label="Find in Downloads" onClick={() => { navigate('Downloads'); setQuery('') }}><Search /></button>
          <svg viewBox="0 0 16 16" fill="currentColor"><rect x="1" y="1" width="14" height="6" rx="3"/><rect x="1" y="9" width="14" height="6" rx="3"/><g fill="#b6a3c4"><circle cx="4" cy="4" r="2"/><circle cx="12" cy="12" r="2"/></g></svg>
          {date?.toLocaleString('en-US', { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }).replaceAll(',', '')}
        </div>
        <div className={styles.shortcuts}>
          <button onClick={() => navigate('Downloads')}><Image src={folderIcon} loading="eager" alt="" width={80} height={80} />Downloads</button>
          <button onClick={() => { open('Finder'); setPreview(samples[3]) }}><Thumbnail file={samples[3]} />Screen Shot.png</button>
        </div>
        <div ref={frame} className={styles.window} data-expanded={expanded} data-hidden={hidden}
          inert={hidden} style={{ translate: expanded ? '0' : `${position.x}px ${position.y}px` }}>
          <div className={styles.lights}>
            <button aria-label="Close window" onClick={() => { setHidden(true); setExpanded(false); setPosition({ x: 0, y: 0 }) }}><span>×</span></button>
            <button aria-label="Minimize window" onClick={() => setHidden(true)}><span>−</span></button>
            <button aria-label={expanded ? 'Restore window' : 'Zoom window'} onClick={() => setExpanded(!expanded)}><span>+</span></button>
          </div>
          {inFinder && <aside>
            <small>Favorites</small>
            {sidebar.map(({ label, Icon }) => (
              <button key={label} data-current={place === label} onClick={() => navigate(label)}><Icon />{label}</button>
            ))}
            <small>Tags</small>
            {folders.map(name => <button key={name} data-current={place === name && name !== 'Documents'} onClick={() => navigate(name)}><i />{name}</button>)}
          </aside>}
          <div className={styles.body}>
            <div className={styles.toolbar} onPointerDown={startDrag} onPointerMove={move}
              onLostPointerCapture={() => { drag.current = null }}
              onDoubleClick={e => { if (!(e.target as Element).closest('button,input')) setExpanded(!expanded) }}>
              {(inFinder || preview) && <button aria-label={preview ? 'Close preview' : 'Back to Downloads'}
                disabled={!preview && place === 'Downloads'} onClick={() => preview ? setPreview(undefined) : navigate('Downloads')}><ChevronLeft /></button>}
              <strong>{title}</strong>
              {inFinder && !preview && <>
                {query !== undefined ? (
                  <div className={styles.search}>
                    <input autoFocus value={query} aria-label="Search files" placeholder="Search" onChange={e => setQuery(e.target.value)} />
                    <button aria-label="Close search" onClick={() => setQuery(undefined)}><X /></button>
                  </div>
                ) : <>
                  <button aria-label="Icon view" aria-pressed={!list} onClick={() => setList(false)}><LayoutGrid /></button>
                  <button aria-label="List view" aria-pressed={list} onClick={() => setList(true)}><List /></button>
                  <button aria-label="Search files" onClick={() => setQuery('')}><Search /></button>
                </>}
                <button className={styles.sort} onClick={() => open('Sorty')}><Image src={sortyIcon} width={24} height={24} alt="" />{sorted ? 'Undo' : 'Organize'}</button>
              </>}
              {app === 'Sorty' && <button onClick={() => navigate('Downloads')}>Cancel</button>}
            </div>
            {preview ? <div className={styles.preview}>
              {preview.image ? <Image src={sitePath('/' + preview.image)} alt={preview.name} width={768} height={500} /> : <pre>{preview.text}</pre>}
            </div> : app === 'Sorty' ? (
              <div className={styles.plan}>
                <Image src={sortyIcon} alt="" width={64} height={64} />
                <h3>{sorted ? 'Undo organization?' : 'Organize Downloads'}</h3>
                <p>{sorted ? `Return all ${samples.length} files to Downloads.` : `Preview where your ${samples.length} files will go.`}</p>
                {folders.map(name => (
                  <div key={name}><Image src={folderIcon} alt="" width={32} height={32} /><b>{name}</b>
                    <span>{samples.filter(file => file.group === name).map(file => file.name).join(', ')}</span>
                  </div>
                ))}
                <button onClick={() => { setSorted(!sorted); navigate('Downloads') }}>{sorted ? 'Undo changes' : 'Apply changes'}</button>
              </div>
            ) : app === 'Calendar' && date ? <CalendarView date={date} /> :
              app === 'Notes' ? <textarea className={styles.memo} aria-label="Demo note" value={note} onChange={e => setNote(e.target.value)} /> :
              <>
                <div className={styles.files} key={app + place + sorted} data-list={list && inFinder} data-folders={showFolders}>
                  {showFolders ? folders.map(name => (
                    <button key={name} onClick={() => navigate(name)}>
                      <Image src={folderIcon} width={80} height={80} alt="" />{name}
                      <small>{samples.filter(file => file.group === name).length} items</small>
                    </button>
                  )) : files.map(file => (
                    <button key={file.name} onClick={() => setPreview(file)}><Thumbnail file={file} />{file.name}</button>
                  ))}
                  {!count && <p>{app === 'Trash' ? <><Trash2 />Trash is empty</> : 'No matching files'}</p>}
                </div>
                <div className={styles.status} role="status">{count} {count === 1 ? 'item' : 'items'}</div>
              </>}
          </div>
        </div>
        <DemoDock active={hidden ? undefined : app} date={date} onOpen={open} />
      </div>
      <button className={styles.hint} onClick={() => open('Sorty')}>
        <MousePointer2 size={16} fill="currentColor" />{sorted ? 'Try undoing the sort' : 'Click Sorty in the Dock to organize Downloads'} <ChevronRight size={15} />
      </button>
    </div>
  )
}
