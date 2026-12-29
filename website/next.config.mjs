/** @type {import('next').NextConfig} */
const basePath = process.env.NEXT_PUBLIC_BASE_PATH || ''

const nextConfig = {
  output: 'export',
  // Start the existing entrance without waiting for separate stylesheet requests.
  experimental: { inlineCss: true },
  trailingSlash: true,
  basePath,
  assetPrefix: basePath,
  productionBrowserSourceMaps: true,
  images: {
    unoptimized: true,
  },
  // CI sets NEXT_SKIP_TYPECHECK=1 when it runs tsc --noEmit in parallel with next build.
  typescript: {
    ignoreBuildErrors: process.env.NEXT_SKIP_TYPECHECK === '1',
  },
}

export default nextConfig
