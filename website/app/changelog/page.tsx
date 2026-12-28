import type { Metadata } from 'next'
import { ArrowUpRight, Bug, FolderGit2, ShieldCheck, Sparkles } from 'lucide-react'
import { ChangelogIcon } from '@/components/changelog-icon'
import { SiteFooter } from '@/components/site-footer'
import { SiteNav } from '@/components/site-nav'
import { PageStructuredData } from '@/components/page-structured-data'
import { GITHUB_URL, OG_IMAGE_PATH, SITE_URL } from '@/lib/site-metadata'
import { ReleaseLink } from './release-link'

export const metadata: Metadata = {
  title: 'Changelog',
  description:
    'See what changed in Sorty across the latest update and previous stable releases.',
  alternates: {
    canonical: '/changelog',
  },
  openGraph: {
    type: 'website',
    title: 'Sorty changelog — Latest releases and updates',
    description:
      'See what changed in Sorty across the latest update and previous stable releases.',
    url: `${SITE_URL}/changelog/`,
    images: [
      {
        url: OG_IMAGE_PATH,
        width: 1102,
        height: 754,
        alt: 'Sorty app interface.',
      },
    ],
  },
  twitter: {
    card: 'summary_large_image',
    title: 'Sorty changelog — Latest releases and updates',
    description:
      'See what changed in Sorty across the latest update and previous stable releases.',
    images: [OG_IMAGE_PATH],
  },
}

const RELEASES = [
  {
    version: '1.3.1',
    date: '2026-11-05',
    title: 'UI cleanup and bug fixes',
    summary:
      'A broad pass of UI cleanup across previews, Settings, onboarding, and completion screens, alongside fixes for providers, feedback, and file handling.',
    highlights: [
      {
        icon: Sparkles,
        title: 'Rename in preview',
        body: 'Edit, regenerate, or revert names before applying a plan, including files left unorganized. Preview counts, AI Summary, and learning notices are clearer. Haptic feedback now focuses on deliberate actions and outcomes.',
      },
      {
        icon: FolderGit2,
        title: 'Review expiring files',
        body: 'Enable Expiring Files in Labs to review old installers, archives, and screenshots from Clean Up in Watched Folders or the menu bar before moving them to Trash.',
      },
      {
        icon: ShieldCheck,
        title: 'Share useful feedback',
        body: 'Attach files, add an optional email address, and preview included diagnostics. Opening a GitHub issue is optional. Attachment delivery across the sandbox boundary is fixed.',
      },
      {
        icon: ShieldCheck,
        title: 'Provider and interface fixes',
        body: 'Fixes cover Codex crashes, AI session lifetime, response-limit recovery, Gemini connection checks, OpenCode routing, Finder icons, window controls, and onboarding minimum size. Analysis hang mitigations still need production confirmation.',
      },
    ],
  },
  {
    version: '1.3.0',
    date: '2026-10-05',
    title: 'Meet the Sorty skill',
    summary:
      'Organize files through a conversation in your agent. Import selected Sorty preferences and Learnings, or continue with the native app. This release also adds OpenCode providers, icon styles, and a DMG installer.',
    highlights: [
      {
        icon: Sparkles,
        title: 'Sorty in your agent',
        body: 'Set up the skill for Codex, Claude Code, OpenCode, Pi, or a custom folder. Organize, rename, find exact duplicates, and restore recorded moves without keeping the app installed.',
      },
      {
        icon: ShieldCheck,
        title: 'Choose what to import',
        body: 'Share selected preferences, exclusions, saved folders, and Learnings. Credentials, bookmarks, consent, and app history stay in the app.',
      },
      {
        icon: FolderGit2,
        title: 'Keep the app when you need it',
        body: 'Continue with App keeps native Finder integration and background watching available. New icon styles and a drag-to-install DMG join this release.',
      },
      {
        icon: ShieldCheck,
        title: 'File operation fixes',
        body: 'Organization and undo guard missing or replaced files. Cross-volume copies preserve edited sources, and concurrent AI batches keep their streams separate.',
      },
    ],
  },
  {
    version: '1.2.1',
    date: '2026-09-23',
    title: 'Bug fixes and less work in the background',
    summary:
      'This maintenance update brings a refreshed app icon, faster launch, lower idle CPU use, more efficient large-folder planning, and fixes across organization, Finder, permissions, and AI providers.',
    highlights: [
      {
        icon: Sparkles,
        title: 'Faster launch',
        body: 'Median time to the first window fell from 2,262 ms to 1,127 ms in a same-machine Release A/B test.',
      },
      {
        icon: FolderGit2,
        title: 'Less background work',
        body: 'Settled idle CPU fell from a 51.4% mean to 0% in a 60-second visible-window test. Hidden timelines, scans, and Finder checks also do less work.',
      },
      {
        icon: Sparkles,
        title: 'Faster large-folder planning',
        body: 'A 1,000-file deep-scan prompt fell from 132,059 tokens to 11,961, and preparation time fell from 12.1 ms to 5.0 ms.',
      },
      {
        icon: ShieldCheck,
        title: 'Refreshed icon and reliability fixes',
        body: 'The main Sorty app icon has new release artwork. Fixes also cover organization, undo, Finder actions, permission recovery, provider errors, and stale status.',
      },
    ],
  },
]

const RELEASE_METRICS = [
  { name: 'Time to first window', before: 2262, after: 1127, unit: 'ms', improvement: '50% faster' },
  { name: 'Settled idle CPU', before: 51.4, after: 0, unit: '%', improvement: 'Near zero' },
  { name: 'Idle CPU when minimized', before: 55, after: 0, unit: '%', improvement: 'Timers pause' },
  { name: 'Idle CPU with animated HUD', before: 51.4, after: 16.5, unit: '%', improvement: 'About 3× lower' },
  { name: '1,000-file prompt size', before: 132059, after: 11961, unit: 'tokens', improvement: '91% fewer' },
  { name: '1,000-file prompt preparation', before: 12.1, after: 5.0, unit: 'ms', improvement: '59% faster' },
  { name: 'Repeated batch manifest', before: 13686, after: 2627, unit: 'tokens', improvement: '81% fewer' },
  { name: 'Duplicate text-feature work', before: 100, after: 14, unit: '% of old work', improvement: '86% less work' },
  { name: 'Progress-line parsing work', before: 100, after: 55, unit: '% of old work', improvement: '45% less work' },
  { name: 'Flight queue work over 120 frames', before: 100, after: 0, unit: '% of old work', improvement: 'O(1) per frame' },
  { name: 'Unicode stream counting, 100 runs', before: 40.6, after: 0, unit: 's', improvement: 'About 40.6 s saved' },
]

const PREVIOUS_RELEASES = [
  {
    version: '1.2.0',
    date: '2026-07-11',
    sections: [
      {
        title: 'New',
        items: [
          'Cloud and external-storage organization, AI clarification before Improve, expanded generation stats, Finder diagnostics, sensitive-action protection, and privacy-safe paths.',
        ],
      },
      {
        title: 'Improved',
        items: [
          'Measured image-analysis progress, clearer live file movement, stronger OpenRouter and cloud reliability, refined storage controls, lower background rendering cost, and a smaller universal download.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'Fresh-download installation and launch, in-app updates from 1.1.2, Finder extension and volume actions, image-analysis feedback, cross-volume storage safety, and main-window recovery.',
        ],
      },
    ],
  },
  {
    version: '1.1.2',
    date: '2026-03-01',
    sections: [
      {
        title: 'Added',
        items: [
          'Preview learnings capture for accepted placements, manual moves, rejections, and rename feedback.',
          'Deeplink automation coverage for exclusions, scans, storage routes, and case-insensitive host matching.',
          'Settings search and focus-target tests across Help, Rules, and deeplink aliases.',
          'Dedicated Finder Integration and Xcode Project agent guides.',
          'Faster debug builds with update and linker deduplication skipping.',
          'A git information injection toggle for rapid development loops.',
          'More precise folder watcher snapshots after in-app file operations.',
          'Detection and filtering for internal file moves and Sorty-generated file system events.',
          'Hover effects, haptics, and glass background support in the About window.',
          'Smoother shimmer effects and progress indicators.',
        ],
      },
      {
        title: 'Changed',
        items: [
          'Streamlined the analysis view into a cleaner, distraction-free interface.',
          'Simplified the folder and file preview by removing legacy destination and validation overlays.',
          'Removed redundant vision batching and OCR language settings.',
          'Reworked the duplicate-files empty state with a clearer call to action.',
          'Improved onboarding spacing, scaling, and truncation.',
          'Refreshed Help and Support actions with compact controls, hover feedback, and haptics.',
          'Renamed the learnings impact metric from Rejected to Reverted.',
          'Simplified releases around one universal app artifact.',
          'Updated the copyright year to 2026.',
          'Improved CI validation coverage and history view defaults.',
          'Allowed all Sparkle update channels and refined the About window appearance.',
        ],
      },
      {
        title: 'Removed',
        items: [
          'Sorting Lab and AI Console.',
          'Manual rename steering and the rename summary.',
          'Quick Rename mode in favor of the unified organization flow.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'Learnings are now captured before preview plan mutations.',
          'Folder watcher snapshots now prevent missed automation events during organization.',
        ],
      },
    ],
  },
  {
    version: '1.1.1',
    date: '2026-02-13',
    sections: [
      {
        title: 'Added',
        items: [
          'A Delete All Data option for wiping usage history, watched folders, and local caches.',
        ],
      },
      {
        title: 'Changed',
        items: [
          'Reset All Settings now returns directly to onboarding.',
          'Custom AI provider endpoints now add a missing URL scheme automatically.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'A potential crash when changing AI configurations rapidly.',
          'Production code-signing entitlement issues.',
          'Completion checkmark rendering and missing menu bar mascot assets in release builds.',
        ],
      },
    ],
  },
  {
    version: '1.1.0',
    date: '2026-02-11',
    sections: [
      {
        title: 'Added',
        items: [
          'Reusable, AI-powered naming presets.',
          'Conflict handling for overwrite, skip, or keep-both decisions.',
          'A one-click installer for the Sorty command-line tool.',
          'Sparkle updates for installing new releases in the app.',
          'Privacy mode for obscuring paths and API keys while sharing your screen.',
        ],
      },
      {
        title: 'Changed',
        items: [
          'Introduced a new visual identity and glass design system.',
          'Redesigned onboarding with a simulated demo and guided walkthrough.',
          'Reorganized settings into focused AI, automation, and system sections.',
          'Added reasoning badges to explain suggested file moves.',
          'Improved semantic duplicate detection and directory scanning performance.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'Folder watcher memory leaks during long-running sessions.',
          'Communication delays between Finder and the main app.',
          'Missing background organization notifications.',
        ],
      },
    ],
  },
  {
    version: '1.0.6',
    date: '2026-02-01',
    sections: [
      {
        title: 'Added',
        items: [
          'In-app automatic updates with download and install progress plus a daily background check on launch.',
          'An Organize Finder Selection button that organizes only the files currently selected in Finder.',
          'A Diagnostics and Logs help section with step-by-step troubleshooting guides.',
        ],
      },
      {
        title: 'Changed',
        items: [
          'The update dialog now downloads and installs updates in place instead of opening a browser.',
          'Finder windows refresh and reveal newly created folders after organizing, when Automation permission is granted.',
          'Faster AI setup with shorter model-list timeouts and connection prewarming.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'The onboarding Automation permission step now detects granted or denied status instead of always showing unknown.',
        ],
      },
    ],
  },
  {
    version: '1.0.5',
    date: '2026-01-31',
    sections: [
      {
        title: 'Added',
        items: [
          'One-click CLI install from Help with installation status and version verification.',
          'Onboarding now requires Files and Folders access before continuing.',
        ],
      },
      {
        title: 'Changed',
        items: [
          'Long-analysis notice with Try Faster Model and Cancel actions.',
          'Folder insights now show the real macOS folder icon.',
          'Files and Folders access is requested through a folder picker and labeled Required, with Automation and Notifications marked Optional.',
          'Provider connection errors now name the specific response problem and suggest likely causes.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'Continuous learning no longer drops steering and file-move events while the Learnings view is locked.',
        ],
      },
    ],
  },
  {
    version: '1.0.4',
    date: '2026-01-29',
    sections: [
      {
        title: 'Added',
        items: [
          'A Software Update dialog with checking progress, release notes, and download for available updates.',
          'A Help downloads section for fetching the CLI tool and source archives from GitHub Releases.',
        ],
      },
      {
        title: 'Fixed',
        items: [
          'AI provider logos now load reliably in both Xcode and distributed builds.',
        ],
      },
    ],
  },
  {
    version: '1.0.3',
    date: '2026-01-29',
    sections: [
      {
        title: 'Fixed',
        items: [
          'Fixed a crash when clicking Get Started during onboarding in the downloaded app.',
        ],
      },
    ],
  },
  {
    version: '1.0.2',
    date: '2026-01-28',
    sections: [
      {
        title: 'Fixed',
        items: [
          'Made history persistence tests deterministic by isolating their settings storage.',
        ],
      },
    ],
  },
  {
    version: '1.0.1',
    date: '2026-01-28',
    sections: [
      {
        title: 'Fixed',
        items: [
          'System notifications now consistently display the Sorty app icon.',
        ],
      },
    ],
  },
  {
    version: '1.0.0',
    date: '2026-01-27',
    sections: [
      {
        title: 'Features',
        items: [
          'AI-powered organization with OpenAI, Anthropic, Groq, Ollama, GitHub Copilot, and Apple Foundation Models.',
          'A learnings profile that adapts suggestions to your organization preferences.',
          'Custom AI personas for different workflows.',
          'Image understanding through vision-capable AI providers.',
          'Finder integration for organizing folders from the context menu.',
          'Workspace health tools for clutter, duplicates, and cleanup suggestions.',
          'An interactive preview for reviewing every proposed move.',
          'Full undo through organization history.',
          'Watched folders for automatic background organization.',
          'Command-line tools and deeplinks for scripts and automations.',
          'Menu bar controls and keyboard navigation.',
        ],
      },
      {
        title: 'Requirements',
        items: [
          'macOS 15.0 or later.',
          'An API key for your preferred provider, or Apple Intelligence for on-device AI features.',
        ],
      },
    ],
  },
]

const SERIES = [
  { version: '1.3', summary: 'Organize files in your agent with the Sorty skill, edit names in preview, and review old files before sending them to Trash.' },
  { version: '1.2', summary: 'Organize cloud and external drives, get clearer progress updates, and spend less time waiting for large folders to scan.' },
  { version: '1.1', summary: 'Save naming presets, resolve conflicts, and teach Sorty how you like your files organized by editing the preview.' },
  { version: '1.0', summary: 'The first release of Sorty for Mac, with AI folder organization, previews, undo, watched folders, and Finder integration.' },
]

const releases = [...RELEASES, ...PREVIOUS_RELEASES]
const month = new Intl.DateTimeFormat('en-US', { month: 'long', year: 'numeric', timeZone: 'UTC' })
const day = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })

function Benchmarks() {
  return (
    <div>
      <h3 className="font-bold">Performance compared with 1.2.0</h3>
      <dl className="my-3 divide-y text-base">
        {RELEASE_METRICS.map(metric => (
          <div key={metric.name} className="py-3">
            <dt className="font-medium">{metric.name}</dt>
            <dd className="flex flex-wrap justify-between gap-x-4 text-muted-foreground tabular-nums">
              <span>{metric.before.toLocaleString('en-US')} → {metric.after.toLocaleString('en-US')} {metric.unit}</span>
              <span>{metric.improvement}</span>
            </dd>
          </div>
        ))}
      </dl>
      <a href={`${GITHUB_URL}/blob/main/docs/performance.md`} className="underline underline-offset-4 hover:text-primary">Full benchmark notes</a>
    </div>
  )
}

function Release({ release }: { release: typeof releases[number] }) {
  const sections = 'highlights' in release
    ? release.highlights.map(({ icon, title, body }) => ({ icon, title, items: [body] }))
    : release.sections.map(({ title, items }) => ({
        icon: title === 'Fixed' ? Bug : Sparkles,
        title: `${title} (${items.length})`,
        items,
      }))

  return (
    <details id={`version-${release.version.replaceAll('.', '-')}`} className="group border-b-2 border-border">
      <summary className="flex list-none items-center gap-4 py-[17px] text-muted-foreground transition-colors hover:text-foreground group-open:text-foreground">
        <span aria-hidden="true" className="relative grid size-[22px] place-items-center opacity-75">
          <span className="absolute h-0.5 w-4 bg-current" />
          <span className="absolute h-4 w-0.5 bg-current" />
        </span>
        <span className="release-number">{release.version}</span>
        {release === releases[0] && <span className="latest-release">Latest</span>}
        <time className="ml-auto text-base text-muted-foreground sm:text-lg" dateTime={release.date}>{day.format(new Date(release.date))}</time>
      </summary>
      <div className="space-y-6 pb-6 pl-[38px] text-lg leading-7 sm:text-xl">
        {'summary' in release && (
          <div>
            <h3 className="mb-2 font-bold">{release.title}</h3>
            <p className="text-muted-foreground">{release.summary}</p>
          </div>
        )}
        {sections.map(({ icon: Icon, title, items }) => (
          <section key={title}>
            <h3 className="mb-2 flex items-center gap-2 font-bold">
              <Icon aria-hidden="true" className="size-[18px] shrink-0" />{title}
            </h3>
            <ul className="space-y-3 text-muted-foreground">
              {items.map(item => <li key={item}>{item}</li>)}
            </ul>
          </section>
        ))}
        {release.version === '1.2.1' && <Benchmarks />}
      </div>
    </details>
  )
}

export default function ChangelogPage() {
  const latest = releases[0].date
  return (
    <main className="document-page relative min-h-screen overflow-x-clip">
      <PageStructuredData
        name="Sorty changelog"
        description="Latest Sorty releases, improvements, and fixes."
        path="/changelog"
        dateModified={latest}
        breadcrumbs={[{ name: 'Sorty', path: '/' }, { name: 'Changelog', path: '/changelog' }]}
      />
      <SiteNav />
      <ReleaseLink />
      <div className="mx-auto max-w-[832px] px-6 pt-12 pb-24 sm:px-8 sm:pt-20">
        <header className="mb-12">
          <h1 className="mb-3 text-[min(15vw,3.75rem)] leading-none font-bold sm:text-8xl">Changelog</h1>
          <p className="changelog-update document-lead flex w-fit items-center gap-2 text-xl text-muted-foreground">
            <ChangelogIcon />
            <time dateTime={latest}>Updated {month.format(new Date(latest))}</time>
          </p>
        </header>
        <div className="release-list space-y-16">
          {SERIES.map(({ version, summary }) => (
            <section key={version}>
              <h2 className="mb-6 text-4xl font-bold">{version}</h2>
              <p className="mb-8 text-xl leading-7">{summary}</p>
              {releases.filter(release => release.version.startsWith(version + '.')).map(release => (
                <Release key={release.version} release={release} />
              ))}
            </section>
          ))}
        </div>
        <a
          href={`${GITHUB_URL}/releases`}
          className="mt-10 inline-flex items-center gap-1 text-lg font-semibold hover:text-primary"
          data-analytics-action="release_history_opened"
          data-analytics-component="cta"
          data-analytics-location="changelog"
          data-analytics-target="github_releases"
        >
          GitHub releases <ArrowUpRight aria-hidden="true" className="action-arrow size-5" />
        </a>
      </div>
      <SiteFooter />
    </main>
  )
}
