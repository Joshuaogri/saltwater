# Saltwater website — setup and current status

## Purpose

This is the first browser interface for the Saltwater fictional police simulation. It provides a navigable project dashboard, the canonical city atlas, blueprint acceptance status, and an honest view of runtime integration readiness.

## Current scope

- **Available:** browser navigation, project dashboard, blueprint test register, read-only city atlas.
- **Not yet connected:** player login/session bridge, browser-to-server command API, live simulation state.
- **Not provided:** mock command execution, fake database data, or browser-side database credentials.

The command runtime already exists in the repository. The missing component is a trusted HTTP transport that authenticates a browser session and resolves it to an existing player identity before calling the runtime. Do not expose the player credential, database URL, authorization internals, or hidden case truth to browser JavaScript.

## Private deployment

**Deployed:** [https://saltwater-test.vercel.app](https://saltwater-test.vercel.app). The Vercel project is saltwater-test under the existing ogrijoshua-5011 team, linked to Joshuaogri/saltwater on main with Root Directory set to website. Vercel Authentication (SSO protection) is enabled for **all deployment targets**, including production. Visitors must sign in to Vercel with an account that has access to the team. The website repository is public, so deployment protection—not an obscure URL—is the access control.

If the team plan does not support protecting production deployments with Vercel Authentication, stop and use Vercel password protection or another authenticated access layer. Do not publish an unprotected production URL and call it private.

## Safety boundaries

1. Never place database credentials or game-session credentials in frontend code or public environment variables.
2. Keep the browser transport server-side and enforce the existing session verifier and authorization gateway on every command.
3. Do not issue a game session by trusting a browser-supplied player/person/principal identifier.
4. Keep the test database separate from production before enabling state-changing commands.
5. No migrations, seed operations, or production database writes are part of this website shell.
6. Do not mark a feature as working until an end-to-end test demonstrates the real runtime response.

## Local preview

Open index.html in a browser. The city atlas loads from the public GitHub raw-file URL and requires an internet connection.

## Next implementation milestone

Build and test the server-side authentication/session transport, then connect a single safe read-only command first. Add state-changing commands only after test-database isolation and end-to-end authorization tests are in place.
