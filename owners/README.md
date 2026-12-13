# Owner configuration (FetchIt)

Each `owners/<owner>/<app>/quadlet/` directory is a FetchIt Quadlet **bundle** for the
VM labeled `owner=<owner>`, `app=<app>`.

- FlightCTL Fleet installs FetchIt with a **fixed** `quadlet` method (no ConfigReload).
- FetchIt polls this repo path and deploys all units at the bundle root to the rootless
  `owner` user on the VM.
- Add or remove apps by adding or deleting `*.container` (and `.env` / volumes) in
  `quadlet/`. Do not put platform agents here.

Demo repo URL is shared with infra; in production this would typically be the team's own Git repo (Fleet would only change `url` / `targetPath` templating).
