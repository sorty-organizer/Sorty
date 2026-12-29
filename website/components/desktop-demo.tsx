'use client'

import { useEffect, useRef, useState, type PointerEvent } from 'react'
import {
  BatteryFull, ChevronLeft, CircleArrowDown, Clock, Eye, File, FolderCheck, ImageIcon,
  LayoutGrid, List, Monitor, PanelLeft, Search, Wifi, X,
} from 'lucide-react'
import { AppleMark } from './mac-download'
import { CURRENT_VERSION } from '@/lib/site-metadata'
import { DemoDock, type DockItem } from './demo-dock'
import { sitePath } from '@/lib/site-paths'
import {
  DemoPlan, PlanNavigation, makePlan, samples, type Mode, type Panel, type Sample,
} from './demo-plan'
import { DemoGlass } from './demo-glass'
import styles from './desktop.module.css'

const stages = [
  { label: 'Downloads', Icon: CircleArrowDown },
  { label: 'Preview', Icon: Eye },
  { label: 'Organized', Icon: FolderCheck },
] as const

const sidebar = [
  { label: 'Recents', Icon: Clock }, { label: 'Desktop', Icon: Monitor },
  { label: 'Documents', Icon: File }, { label: 'Downloads', Icon: CircleArrowDown },
  { label: 'Pictures', Icon: ImageIcon },
]
const folderIcon = sitePath('/desktop/folder.svg')
const sortyIcon = sitePath('/sorty-icon-128.webp')

function focusPreview(node: HTMLDivElement | null) {
  node?.focus({ preventScroll: true })
}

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

function formatMenuClock(date: Date) {
  return date.toLocaleString('en-US', {
    weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit',
  }).replaceAll(',', '')
}

function MenuClock() {
  const [label, setLabel] = useState<string | null>(null)

  useEffect(() => {
    let timer: number | undefined

    const clear = () => {
      if (timer === undefined) return
      window.clearTimeout(timer)
      timer = undefined
    }

    const tick = () => {
      clear()
      if (document.hidden) return
      const now = new Date()
      setLabel(formatMenuClock(now))
      const msUntilNextMinute = Math.max(50, (60 - now.getSeconds()) * 1000 - now.getMilliseconds())
      timer = window.setTimeout(tick, msUntilNextMinute)
    }

    const handleVisibility = () => {
      if (document.hidden) clear()
      else tick()
    }

    tick()
    document.addEventListener('visibilitychange', handleVisibility)
    return () => {
      clear()
      document.removeEventListener('visibilitychange', handleVisibility)
    }
  }, [])

  return <span className={styles.clock} aria-hidden={label === null}>{label ?? '\u00a0'}</span>
}

function useWindowDrag(expanded: boolean) {
  const position = useRef({ x: 0, y: 0 })
  const pendingFrame = useRef<number | null>(null)
  const drag = useRef<{ x: number; y: number } | null>(null)
  const frame = useRef<HTMLDivElement>(null)

  useEffect(() => () => {
    if (pendingFrame.current !== null) cancelAnimationFrame(pendingFrame.current)
  }, [])

  function resetPosition() {
    drag.current = null
    position.current = { x: 0, y: 0 }
    if (pendingFrame.current !== null) cancelAnimationFrame(pendingFrame.current)
    pendingFrame.current = null
    frame.current?.style.removeProperty('--drag-position')
  }

  function startDrag(event: PointerEvent) {
    if (expanded || (event.target as Element).closest('button, input, select')) return
    event.currentTarget.setPointerCapture(event.pointerId)
    drag.current = { x: event.clientX - position.current.x, y: event.clientY - position.current.y }
  }

  function move(event: PointerEvent) {
    const node = frame.current
    if (!node || !drag.current || !event.currentTarget.hasPointerCapture(event.pointerId)) return
    const limit = (n: number, max: number) => Math.min(max, Math.max(-max, n))
    position.current = {
      x: limit(event.clientX - drag.current.x, node.offsetLeft),
      y: limit(event.clientY - drag.current.y, node.offsetTop * .54),
    }
    if (pendingFrame.current !== null) return
    pendingFrame.current = requestAnimationFrame(() => {
      pendingFrame.current = null
      const { x, y } = position.current
      node.style.setProperty('--drag-position', `${x}px ${y}px`)
    })
  }

  function endDrag() {
    drag.current = null
  }

  return { frame, resetPosition, startDrag, move, endDrag }
}

export function DesktopDemo() {
  const [menu, setMenu] = useState<string>()
  const [app, setApp] = useState<DockItem>('Sorty')
  const [hidden, setHidden] = useState(false)
  const [expanded, setExpanded] = useState(false)
  const [sidebarHidden, setSidebarHidden] = useState(false)
  const [list, setList] = useState(false)
  const [panel, setPanel] = useState<Panel>('Organize')
  const [mode, setMode] = useState<Mode>('Organize & Rename')
  const [excluded, setExcluded] = useState<string[]>([])
  const [applied, setApplied] = useState(false)
  const plan = makePlan(mode, excluded)
  const organized = applied && mode !== 'Rename Only'
  const [place, setPlace] = useState('Downloads')
  const [preview, setPreview] = useState<Sample>()
  const [query, setQuery] = useState<string>()
  const { frame, resetPosition, startDrag, move, endDrag } = useWindowDrag(expanded)

  function open(target: DockItem, nextPanel: Panel = applied ? 'History' : 'Organize') {
    if (target !== app) resetPosition()
    setMenu(undefined)
    setHidden(false)
    setPreview(undefined)
    setQuery(undefined)
    if (target === 'Sorty') setPanel(nextPanel)
    setApp(target)
  }

  function navigate(destination: string) {
    open('Finder')
    setPlace(destination)
  }

  const inFinder = app === 'Finder'
  const isFolder = organized && plan.folders.includes(place)
  const showFolders = place === 'Downloads' && organized && !query
  const files = (applied ? plan.results : samples).filter(file => {
    if (query && !file.name.toLowerCase().includes(query.toLowerCase())) return false
    if (place === 'Pictures') return !!file.image
    if (place === 'Desktop') return file.image === 'sorty-app-768.webp'
    if (showFolders) return !file.group
    if (isFolder) return file.group === place
    return place !== 'Documents' || file.group === 'Documents'
  })
  const title = preview?.name ?? (inFinder ? place : panel === 'Organize' ? 'Organize Files' : panel)
  function changePanel(next: Panel) {
    setPanel(next)
    setPreview(undefined)
  }

  function switchView(asList: boolean) {
    open('Finder')
    setList(asList)
  }

  const appLabel = hidden ? 'Finder' : app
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
      { label: applied ? 'Review History' : 'Organize Downloads…', run: () => open('Sorty') },
      { label: 'Show Downloads in Finder', run: () => navigate('Downloads') },
    ] },
    { title: 'View', commands: [
      { label: sidebarHidden ? 'Show Sidebar' : 'Hide Sidebar', run: () => setSidebarHidden(!sidebarHidden) },
      ...(appLabel === 'Finder' ? [
        { label: 'as Icons', run: () => switchView(false) },
        { label: 'as List', run: () => switchView(true) },
      ] : [
        { label: 'History', run: () => open('Sorty', 'History') },
        { label: 'Exclusions', run: () => open('Sorty', 'Exclusions') },
      ]),
    ] },
  ]
  const stage = applied ? 2 : !hidden && !inFinder ? 1 : 0
  function showStage(index: number) {
    setApplied(index === 2)
    if (index === 0) setExcluded([])
    if (index === 0) setMode('Organize & Rename')
    setList(false)
    setExpanded(false)
    resetPosition()
    setPlace('Downloads')
    open(index === 1 ? 'Sorty' : 'Finder', 'Organize')
    const desktop = frame.current?.parentElement
    if (desktop && desktop.getBoundingClientRect().top < 0) {
      desktop.scrollIntoView({ block: 'start' })
    }
  }

  function describeStage() {
    if (hidden) return <>The window is hidden. <strong>Pick an app in the Dock to bring it back.</strong></>
    if (preview) return <><strong>{preview.name}</strong> Press Escape or use the back arrow to close this preview.</>
    if (!inFinder) {
      if (panel === 'Exclusions' && !applied) return <>Choose which sample files to leave untouched in Downloads.</>
      if (applied) return <><strong>Changes saved in History.</strong> Undo to restore the original names and locations.</>
      if (panel === 'History') return <>Apply a plan to see the changes here.</>
      return <><strong>Preview sample files.</strong> Try a different mode or open a file before you apply.</>
    }
    if (isFolder) return <><strong>{place}.</strong> Use the back arrow to return to Downloads.</>
    if (applied) return <><strong>{plan.summary}.</strong> Open History to undo the changes.</>
    return <><strong>Try it with sample files.</strong> Click Organize to see Sorty’s plan for Downloads.</>
  }

  const count = files.length + (showFolders ? plan.folders.length : 0)

  return (
    <div id="how-it-works" className={styles.demo}>
      <div className={styles.desktop} role="group" aria-label="Interactive Mac desktop with sample files"
        onKeyDown={event => {
          if (event.key !== 'Escape') return
          if (menu) setMenu(undefined)
          else if (preview) setPreview(undefined)
          else if (query !== undefined) setQuery(undefined)
          else if (expanded) setExpanded(false)
          else navigate('Downloads')
        }}>
        <picture className={styles.wallpaper}>
          <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcSet={sitePath('/desktop/golden-gate-dark-mobile.webp')} />
          <source media="(max-width: 600px)" srcSet={sitePath('/desktop/golden-gate-mobile.webp')} />
          <source media="(prefers-color-scheme: dark)" srcSet={sitePath('/desktop/golden-gate-dark.webp')} />
          <img src={sitePath('/desktop/golden-gate.webp')} alt="" loading="eager" fetchPriority="high" decoding="async" />
        </picture>
        <div className={styles.menu} onBlur={event => {
          if (!event.currentTarget.contains(event.relatedTarget)) setMenu(undefined)
        }}>
          {menus.map(({ title: name, commands }) => (
            <div key={name} onPointerEnter={event => {
              if (menu && event.pointerType === 'mouse') setMenu(name)
            }}>
              {menu === name && <DemoGlass clear />}
              <button aria-label={name + ' menu'} aria-expanded={menu === name}
                onClick={e => { e.currentTarget.focus({ preventScroll: true }); setMenu(menu === name ? undefined : name) }}>
                {name === 'Apple' ? <AppleMark /> : name}
              </button>
              {menu === name && <div className={styles.dropdown}>
                <DemoGlass clear frost={9} />
                {commands.map(command => (
                  <button key={command.label} onClick={() => { setMenu(undefined); command.run() }}>{command.label}</button>
                ))}
              </div>}
            </div>
          ))}
          <i /><BatteryFull /><Wifi />
          <button aria-label="Find in Downloads" onClick={() => { navigate('Downloads'); setQuery('') }}><Search /></button>
          <svg viewBox="0 0 16 16" fill="currentColor"><rect x="1" y="1" width="14" height="6" rx="3"/><rect x="1" y="9" width="14" height="6" rx="3"/><g fill="#b6a3c4"><circle cx="4" cy="4" r="2"/><circle cx="12" cy="12" r="2"/></g></svg>
          <MenuClock />
        </div>
        <div ref={frame} className={styles.window} data-sorty={!inFinder} data-collapsed={sidebarHidden} data-expanded={expanded} data-hidden={hidden}
          inert={hidden}>
          <div className={styles.lights}>
            <button aria-label="Close window" onClick={() => { setHidden(true); setExpanded(false); resetPosition() }}><span>×</span></button>
            <button aria-label="Minimize window" onClick={() => setHidden(true)}><span>−</span></button>
            <button aria-label={expanded ? 'Restore window' : 'Zoom window'} onClick={() => setExpanded(!expanded)}><span>+</span></button>
          </div>
          <button className={styles.sidebarToggle} aria-label={sidebarHidden ? 'Show sidebar' : 'Hide sidebar'}
            aria-expanded={!sidebarHidden} onClick={() => setSidebarHidden(!sidebarHidden)}><PanelLeft /></button>
          {!inFinder && <PlanNavigation panel={panel} onSelect={changePanel} />}
          {inFinder && <aside>
            <DemoGlass />
            <small>Favorites</small>
            {sidebar.map(({ label, Icon }) => (
              <button key={label} data-current={place === label} onClick={() => navigate(label)}><Icon />{label}</button>
            ))}
          </aside>}
          <div key={app} className={styles.body}>
            <div className={styles.toolbar} onPointerDown={startDrag} onPointerMove={move}
              onLostPointerCapture={endDrag}
              onDoubleClick={e => { if (!(e.target as Element).closest('button,input,select')) setExpanded(!expanded) }}>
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
                  <div className={styles.views}>
                    <button aria-label="Icon view" aria-pressed={!list} onClick={() => setList(false)}><LayoutGrid /></button>
                    <button aria-label="List view" aria-pressed={list} onClick={() => setList(true)}><List /></button>
                  </div>
                  <button aria-label="Search files" onClick={() => setQuery('')}><Search /></button>
                </>}
                <button className={styles.sort} onClick={() => open('Sorty')}><img src={sortyIcon} width={24} height={24} alt="" loading="lazy" decoding="async" />{applied ? 'History' : 'Organize'}</button>
              </>}
              {!inFinder && !preview && <>
                <select className={styles.panelPicker} aria-label="Sorty view" value={panel}
                  onChange={event => changePanel(event.target.value as Panel)}>
                  <option>Organize</option><option>History</option><option>Exclusions</option>
                </select>
                <button onClick={() => navigate('Downloads')}>Finder</button>
              </>}
            </div>
            {preview && <div className={styles.preview} tabIndex={-1} ref={focusPreview}>
              {preview.image ? <img src={sitePath('/' + preview.image)} alt={preview.name} width={768} height={500} loading="lazy" decoding="async" /> : <pre>{preview.text}</pre>}
            </div>}
            {!inFinder ? (
              <DemoPlan panel={panel} mode={mode} excluded={excluded} applied={applied} plan={plan}
                onMode={setMode} onExclude={setExcluded} onPreview={setPreview} onPanel={changePanel}
                onApply={value => { setApplied(value); navigate('Downloads') }}
                onFinder={() => navigate('Downloads')} />
            ) : !preview && (
              <>
                <div className={styles.files} key={app + place + applied} data-list={list && inFinder} data-folders={showFolders}>
                  {showFolders && plan.folders.map(name => {
                    const size = plan.results.filter(file => file.group === name).length
                    return (
                      <button key={name} onClick={() => navigate(name)}>
                        <img src={folderIcon} width={80} height={80} alt="" loading="lazy" decoding="async" />{name}
                        <small>{size} {size === 1 ? 'item' : 'items'}</small>
                      </button>
                    )
                  })}
                  {files.map(file => (
                    <button key={file.name} onClick={() => setPreview(file)}><Thumbnail file={file} />{file.name}</button>
                  ))}
                  {!count && <p>No matching files</p>}
                </div>
                <div className={styles.status} role="status">{count} {count === 1 ? 'item' : 'items'}</div>
              </>)}
          </div>
        </div>
        <DemoDock active={hidden ? undefined : app} onOpen={open} />
      </div>
      <div className={styles.stages} role="group" aria-label="Try organizing sample files">
        <span aria-hidden style={{ translate: `${stage * 100}% 0` }} />
        {stages.map(({ label, Icon }, index) => (
          <button key={label} type="button" disabled={index === 2 && !plan.changes.length} aria-pressed={stage === index} onClick={() => showStage(index)}>
            <Icon size={17} strokeWidth={2.4} aria-hidden />{label}
          </button>
        ))}
      </div>
      <div className={styles.caption} aria-live="polite">
        <p key={hidden ? 'hidden' : preview?.name ?? app + place + applied}>{describeStage()}</p>
      </div>
    </div>
  )
}
