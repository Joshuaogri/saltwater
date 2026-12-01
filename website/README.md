# Saltwater Simulation Workstation — Website

## Purpose

The browser website is the detailed interface catalogue for the fixed Saltwater BP-01–BP-44 blueprint. It is a laptop-style, text-first police and city simulation workstation. Every blueprint division has a dedicated workspace. Additional detailed workspaces cover the city, roads, property, businesses, organisations and the police academy.

## Deployment

- URL: https://saltwater-test.vercel.app
- Vercel project: saltwater-test
- Repository: Joshuaogri/saltwater
- Branch: main only
- Root directory: website
- Access: Vercel Authentication (SSO protection) enabled for all deployment targets.

## Interface coverage

- Home / command desk and all 44 BP division workspaces.
- BP02: districts, neighbourhoods, road register, road segments, bridges, addresses, access and master map.
- BP04: property, buildings, premises, units, ownership, tenure, maintenance, security, lifecycle, businesses, organisations, establishments, facilities and service dependencies.
- BP32: academy home, course catalogue, curriculum, recruit cohorts, instructors, timetable, attendance, assessments, qualifications, remediation and development plans.
- BP40: workstation navigation, command console, record views, search and visual views.
- BP43: evidence-based acceptance summary.

## Truthful capability status

This is an interface and navigation expansion. It does not claim all 44 domain services are implemented or connected. Each division's implementation status is labelled. The BP32 academy workspace is a detailed design view only: BP-32 is DESIGNED_DRAFT and implementation/testing have not started. Business canon requires at least 10,000 businesses; the website does not claim an actual registry total until verified from authoritative data. Property-world figures are from the versioned source summary and do not imply production Neon seeding.

The player console remains disconnected until a server-side authentication and command adapter securely resolves an authenticated session to the existing player runtime. No mock command responses are generated.

## Security and simulation boundaries

1. No database credentials, player tokens or private game records are embedded in browser JavaScript.
2. Browser code does not connect directly to Neon.
3. No production Neon writes, migrations, imports or seeds are performed by this website.
4. A visible workspace does not grant permission to read or mutate domain records.
5. Hidden case truth is not exposed. The exact bingo reveal rule remains owned by the investigation runtime.
6. Navigation, rendering, map viewing and page changes never advance simulation time.
7. A feature is labelled live only after its owning service, permission boundary and end-to-end test are connected.

## Local preview

Open index.html in a browser. The map embed loads the SVG atlas from GitHub and requires internet access.

## Next technical milestone

Connect authenticated, permission-filtered, read-only domain APIs incrementally, starting with player session/status and BP02/BP04 read views. Keep the API server-side and use a separate test database before enabling state-changing actions.
