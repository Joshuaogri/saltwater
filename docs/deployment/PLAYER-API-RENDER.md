# Saltwater standalone player API

This service hosts the existing PKG-005 player command runtime through the
existing PKG-006 trusted host adapter. It is designed for the GitHub Pages
frontend and the isolated Neon branch `saltwater-game-runtime`.

## Render setup

Create a Web Service from this repository and select the included
`render.yaml` Blueprint. Use the Free instance for initial gameplay testing.
Render's free service sleeps after 15 minutes idle and may take about a minute
to wake. It is a test/hobby tier, not an always-on production service.

Set these secret environment values in Render:
- `SALTWATER_RUNTIME_DATABASE_URL`: connection string for the isolated
  `saltwater-game-runtime` Neon branch, using the restricted
  `saltwater_runtime_app` role. Never use the production branch URL.
- `SALTWATER_PLAYER_ACCESS_KEY`: create a long random sign-in key and keep it
  private. Do not commit it to GitHub or put it in website files.

The player and principal IDs and GitHub Pages origin are prefilled in
`render.yaml`. The API returns a short-lived game session credential after
sign-in; the browser must keep it in memory and send it only as a Bearer token.
No cross-site cookies are used.

## Endpoints
- `GET /health`: service health.
- `POST /api/player/bootstrap`: JSON body `{"access_key":"..."}`; returns a
  short-lived player session credential.
- `POST /api/player/command`: Bearer session plus JSON
  `{"command_text":"status"}`; executes through the existing trusted adapter.
- `GET /api/player/road-navigation/position`: Bearer session; reads the authenticated player's latest BP03 movement location, or reports that no position has been recorded.
- `POST /api/player/road-navigation/preview`: Bearer session plus JSON `{"mode":"car|walk","origin_ref":"...","destination_ref":"..."}`; resolves a read-only route against accepted BP02 geography. It never moves the player or advances the clock.

Production Neon remains untouched.
