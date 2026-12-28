'use client'

import Image from 'next/image'
import { useState } from 'react'
import {
  Airplay, BatteryFull, ChevronLeft, ChevronRight, CircleArrowDown, Clock,
  Columns2, File, LayoutGrid, List, Monitor, Search, Share, ToggleRight, Undo2, Wifi,
} from 'lucide-react'
import { AppleMark } from './mac-download'
import { sitePath } from '@/lib/site-paths'

const samples = [
  ['Invoice.pdf', 'Documents'], ['Sierra.jpg', 'Photos'], ['Ideas.txt', 'Documents'],
  ['Budget.xlsx', 'Finance'], ['Sunset.jpg', 'Photos'], ['Report.pdf', 'Documents'],
  ['Expenses.xlsx', 'Finance'], ['Notes.txt', 'Documents'], ['Peaks.jpg', 'Photos'],
] as const
const folders = [...new Set(samples.map(([, group]) => group))]

export function DesktopDemo() {
  const [sorted, setSorted] = useState(false)
  const [folder, setFolder] = useState<(typeof folders)[number]>()
  const files = samples.filter(([, group]) => !folder || group === folder)
  const showFolders = sorted && !folder

  return (
    <div id="how-it-works" className="desktop" style={{ backgroundImage: `url(${sitePath('/sierra.webp')})` }}>
      <div className="menu-bar" aria-hidden="true">
        <div><AppleMark /><strong>Finder</strong><span>File</span><span>Edit</span><span>View</span><span>Go</span></div>
        <div><BatteryFull /><Wifi /><Search /><ToggleRight /> Mon 9:41 AM</div>
      </div>
      <div className="finder">
        <aside aria-hidden="true">
          <div className="traffic"><i /><i /><i /></div>
          <small>Favorites</small>
          <span><Airplay /> AirDrop</span><span><Clock /> Recents</span>
          <span><Monitor /> Desktop</span><span><File /> Documents</span>
          <span><CircleArrowDown /> Downloads</span>
        </aside>
        <div className="finder-body">
          <div className="toolbar">
            {folder ? <button aria-label="Back to Downloads" onClick={() => setFolder(undefined)}><ChevronLeft /></button> : <ChevronLeft />}
            <ChevronRight /><strong>{folder ?? 'Downloads'}</strong>
            <LayoutGrid /><List /><Columns2 /><Share /><Search />
          </div>
          <div className="file-grid" key={folder ?? String(sorted)}>
            {showFolders ? folders.map(name => (
              <button key={name} onClick={() => setFolder(name)}>
                <span className="folder" aria-hidden="true"><i /></span>{name}
                <small>{samples.filter(([, group]) => group === name).length} items</small>
              </button>
            )) : files.map(([name, group]) => (
              <div key={name}>
                {group === 'Photos' ? (
                  <span className="photo" style={{ backgroundImage: `url(${sitePath('/sierra.webp')})`, backgroundPosition: `${name === 'Sierra.jpg' ? 0 : name === 'Sunset.jpg' ? 55 : 100}% center` }} />
                ) : (
                  <span className="paper" data-type={name.split('.')[1]} />
                )}
                {name}
              </div>
            ))}
          </div>
          <span className="sr-only" role="status">{folder ?? (sorted ? 'Sorted into three folders' : 'Nine sample files in Downloads')}</span>
        </div>
      </div>
      <button className="sort-action" onClick={() => { setFolder(undefined); setSorted(!sorted) }}>
        <Image src={sitePath('/sorty-icon.webp')} alt="" width={32} height={32} />
        {sorted ? 'Undo organization' : 'Organize with Sorty'}
        {sorted && <Undo2 size={17} />}
      </button>
    </div>
  )
}
