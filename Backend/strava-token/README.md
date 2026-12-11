# Strava token function (Vercel)

The only server piece of RunScape AR. Strava's OAuth token endpoint needs the app's **client
secret**, which must never ship inside the iPhone app. This function adds the secret, forwards the
exchange to Strava, and returns only the token fields. It stores nothing and logs no tokens.

- `POST /api/token` `{ client_id, code }` → `{ access_token, refresh_token, expires_at, athlete: { id } }`
- `POST /api/refresh` `{ client_id, refresh_token }` → same shape

Everything else (listing routes and activities, downloading GPX) goes from the phone straight to
Strava with the user's access token.

## Deploy once

1. On vercel.com: **Add New → Project → Import** this GitHub repository.
2. **Root Directory**: `Backend/strava-token`. Framework preset: **Other**. No build command.
3. **Environment Variables** (Production): `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` from
   strava.com/settings/api. Never commit them.
4. Deploy. Check: `curl -X POST https://<project>.vercel.app/api/token -d '{}'` answers `400`.
5. In Xcode, set the app target's build setting `STRAVA_TOKEN_URL` to
   `https://<project>.vercel.app/api` (Debug and Release).
6. On strava.com/settings/api, set **Authorization Callback Domain** to `localhost`
   (the app's redirect is `runscapear://localhost/callback`).

After that it needs no changes: pushes to other folders don't affect it.

## Before the App Store

Strava limits new API apps to one connected athlete (you). Request a capacity increase from Strava
before release; their review asks for screenshots of the "Connect with Strava" button and the
"Powered by Strava" attribution, both already in the app.

## Test

```bash
npm test
```
