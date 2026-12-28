import { useState } from 'react'
import {
  ArrowRight, CheckCircle2, ChevronRight, EyeOff, FolderOpen, History, Undo2,
} from 'lucide-react'
import { sitePath } from '@/lib/site-paths'
import { DemoGlass } from './demo-glass'
import styles from './desktop.module.css'

export const samples = [
  { name: 'IMG_0842.jpg', suggested: 'Sierra Ridge.jpg', group: 'Images', image: 'sierra.webp', thumb: 'sierra-thumb.webp', position: 'left' },
  { name: 'Invoice.pdf', suggested: 'Design Invoice 0842.pdf', group: 'Finance', text: 'Invoice 0842\n\nDesign services     $950\nPhotography        $450\n\nTotal due          $1,400' },
  { name: 'Trip notes.txt', suggested: 'Sierra Packing List.txt', group: 'Documents', text: 'Sierra trip\n\nPack the tripod and extra batteries. Meet at the trailhead before sunrise.' },
  { name: 'Screen Shot.png', suggested: 'Sorty Window.png', group: 'Images', image: 'sorty-app-768.webp', thumb: 'sorty-app-thumb.webp' },
  { name: 'Budget.xlsx', suggested: 'Sierra Trip Budget.xlsx', group: 'Finance', text: 'Trip budget\n\nTrain tickets    $145\nHotel            $320\nMeals            $120' },
  { name: 'Brief.pdf', suggested: 'Photography Brief.pdf', group: 'Documents', text: 'Project brief\n\nA collection of photographs of the Sierra Nevada at first light. Deliver six landscape images for print.' },
  { name: 'Sunrise.jpg', suggested: 'Sierra Sunrise.jpg', group: 'Images', image: 'sierra.webp', thumb: 'sierra-thumb.webp', position: 'right' },
  { name: 'Expenses.xlsx', suggested: 'Print Expenses.xlsx', group: 'Finance', text: 'Expenses\n\nFilm       $44\nPrints     $65\nFrames     $90' },
  { name: 'Ideas.txt', suggested: 'Exhibition Ideas.txt', group: 'Documents', text: 'Exhibition ideas\n\nFirst light\nAbove the clouds\nMountain shadows' },
  { name: 'Wallpaper.jpg', suggested: 'Mountain Wallpaper.jpg', group: 'Images', image: 'hero-local-background.webp', thumb: 'hero-local-background-thumb.webp' },
]
export type Sample = typeof samples[number]
const folders = [...new Set(samples.map(file => file.group))]
const extensions = [...new Set(samples.map(file => file.name.split('.').pop()!))]
const modes = ['Organize Only', 'Organize & Rename', 'Rename Only'] as const
export type Mode = typeof modes[number]
const panels = [
  { label: 'Organize', Icon: FolderOpen },
  { label: 'History', Icon: History },
  { label: 'Exclusions', Icon: EyeOff },
] as const
export type Panel = typeof panels[number]['label']

export function makePlan(mode: Mode, excluded: string[]) {
  const changes = samples.filter(file => !excluded.some(ext => file.name.endsWith('.' + ext)))
  const results = samples.map(file => {
    const included = changes.includes(file)
    return {
      ...file,
      name: included && mode !== 'Organize Only' ? file.suggested : file.name,
      group: included && mode !== 'Rename Only' ? file.group : '',
    }
  })
  const destinations = folders.filter(folder => results.some(file => file.group === folder))
  const action = mode === 'Rename Only' ? 'renamed' : mode === 'Organize Only' ? 'moved' : 'moved and renamed'
  const summary = `${changes.length} ${changes.length === 1 ? 'file' : 'files'} ${action}`
  return { changes, results, folders: destinations, summary }
}

export function PlanNavigation({ panel, onSelect }: { panel: Panel; onSelect: (panel: Panel) => void }) {
  return (
    <aside>
      <DemoGlass />
      {panels.map(({ label, Icon }) => (
        <button key={label} aria-pressed={panel === label} onClick={() => onSelect(label)}>
          <Icon />{label}
        </button>
      ))}
    </aside>
  )
}

type PlanProps = {
  panel: Panel
  mode: Mode
  excluded: string[]
  applied: boolean
  plan: ReturnType<typeof makePlan>
  onMode: (mode: Mode) => void
  onExclude: (extensions: string[]) => void
  onPreview: (file: Sample) => void
  onPanel: (panel: Panel) => void
  onApply: (apply: boolean) => void
  onFinder: () => void
}

export function DemoPlan({
  panel, mode, excluded, applied, plan, onMode, onExclude, onPreview, onPanel, onApply, onFinder,
}: PlanProps) {
  const [collapsed, setCollapsed] = useState<string[]>(['Finance', 'Documents'])
  const { changes, folders, summary } = plan

  if (panel === 'Exclusions') return (
    <div className={styles.rules}>
      <strong>Exclude by file extension</strong>
      <p>{applied ? 'Undo in History to edit this plan.' : 'Excluded files keep their names and stay in Downloads.'}</p>
      {extensions.map(ext => (
        <label key={ext}>
          <input type="checkbox" checked={excluded.includes(ext)} disabled={applied}
            onChange={e => onExclude(e.target.checked ? [...excluded, ext] : excluded.filter(item => item !== ext))} />
          .{ext}
          <small>{samples.filter(file => file.name.endsWith('.' + ext)).length} in Downloads</small>
        </label>
      ))}
      <button className={styles.primary} onClick={() => onPanel(applied ? 'History' : 'Organize')}>
        {applied ? 'View History' : 'Review plan'}
      </button>
    </div>
  )

  if (panel === 'History' && !applied) return (
    <div className={styles.empty}>
      <History /><strong>No changes yet</strong>
      <button className={styles.primary} onClick={() => onPanel('Organize')}>Preview Downloads</button>
    </div>
  )

  function renderFile(file: Sample) {
    return (
      <button className={styles.change} key={file.name} onClick={() => onPreview(file)}>
        {file.image ? <img src={sitePath('/' + file.thumb)} width={28} height={20} alt="" loading="eager" fetchPriority="low" decoding="async" /> :
          <small data-type={file.name.split('.')[1]}>{file.name.split('.')[1]}</small>}
        <span>{file.name}</span>
        {mode !== 'Organize Only' && <><ArrowRight /><b>{file.suggested}</b></>}
      </button>
    )
  }

  return (
    <div className={styles.plan}>
      <div className={styles.source}>
        <img src={sitePath('/desktop/folder.svg')} width={36} height={36} alt="" loading="eager" fetchPriority="low" decoding="async" />
        <strong>Downloads</strong>
        {applied ? <span>{summary}</span> :
          <div className={styles.modes} role="group" aria-label="Organization mode">
            {modes.map(item => (
              <button key={item} aria-pressed={item === mode} onClick={() => onMode(item)}>{item}</button>
            ))}
          </div>}
      </div>
      <div className={styles.totals}>
        <strong>{applied ? mode : 'Preview'}</strong>
        <span role="status">
          {changes.length} {changes.length === 1 ? 'file' : 'files'}
          {folders.length > 0 && ` · ${folders.length} ${folders.length === 1 ? 'folder' : 'folders'}`}
          {excluded.length > 0 && ` · ${samples.length - changes.length} excluded`}
        </span>
      </div>
      <div className={styles.tree} key={mode}>
        {!changes.length && <button onClick={() => onPanel('Exclusions')}>All files excluded. Edit exclusions</button>}
        {mode === 'Rename Only' ? changes.map(renderFile) : folders.map(folder => {
          const children = changes.filter(file => file.group === folder)
          const closed = collapsed.includes(folder)
          return (
            <div key={folder}>
              <button className={styles.folder} aria-expanded={!closed}
                onClick={() => setCollapsed(closed ? collapsed.filter(item => item !== folder) : [...collapsed, folder])}>
                <ChevronRight /><img src={sitePath('/desktop/folder.svg')} width={20} height={20} alt="" loading="eager" fetchPriority="low" decoding="async" />
                <strong>{folder}</strong><small>({children.length} {children.length === 1 ? 'file' : 'files'})</small>
              </button>
              {!closed && children.map(renderFile)}
            </div>
          )
        })}
      </div>
      <div className={styles.actions}>
        <button onClick={onFinder}>{applied ? 'Show in Finder' : 'Cancel'}</button>
        {applied ?
          <button className={styles.primary} onClick={() => onApply(false)}><Undo2 />Undo changes</button> :
          <button className={styles.primary} disabled={!changes.length} onClick={() => onApply(true)}>
            <CheckCircle2 />Apply
          </button>}
      </div>
    </div>
  )
}
