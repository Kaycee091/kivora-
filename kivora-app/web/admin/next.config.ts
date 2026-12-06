import type { NextConfig } from 'next';

const nextConfig: NextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  async headers() {
    return [
      {
        source: '/:path*',
        headers: [
          { key: 'X-Frame-Options', value: 'DENY' },
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'same-origin' },
        ],
      },
    ];
  },
  // Old addresses from the earlier admin pages.
  async redirects() {
    return [
      { source: '/members', destination: '/users', permanent: false },
      { source: '/members/requests', destination: '/requests', permanent: false },
      { source: '/members/:id*', destination: '/users', permanent: false },
      { source: '/branches/:id/:rest(geofence|managers|network)', destination: '/branches/:id', permanent: false },
      { source: '/:old(attendance|audit|exports|organization|policies|reports|schedules|security)/:rest*', destination: '/', permanent: false },
      { source: '/settings/operations', destination: '/settings', permanent: false },
    ];
  },
};

export default nextConfig;
