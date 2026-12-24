# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step:** all six phases are built and pass the automatic phone test. Next: fix what the user finds on a real phone, then what is still marked *Not done* and *Partly done*, then iOS
- **APKs** (need a GitHub sign-in, kept until March 2027): Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-68](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51490484027/artifacts/17728353538), Phase 3 [cutvex-64](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483420013/artifacts/17724899528), Phase 4 [cutvex-66](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483421033/artifacts/17726940717), Phase 5 [cutvex-72](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503705259/artifacts/17733879418), Phase 6 [cutvex-73](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503708501/artifacts/17733508951). Phase 6 contains everything
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. Nothing has been tried on a real phone yet.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the paid AI tools** (folder `backend/`). Any host that runs a Dockerfile works, for example Render, Railway or Fly.io.
   Enter these settings there, never in the app or in this repository:

   | Setting | What for | Where to get it |
   |---|---|---|
   | `APP_TOKEN` | A long password you make up; type the same one in the app | - |
   | `OPENAI_API_KEY` | AI Agent, scripts, automatic captions (16, 20, 73) | platform.openai.com |
   | `FAL_KEY` | AI pictures, videos and stickers (13, 14, 15, 80) | fal.ai |
   | `ELEVENLABS_API_KEY` | Voice cloning (22) | elevenlabs.io |

   Then open a project, tap AI Agent > Server, and enter the server's https address and the password. Set a spending limit with each service.
3. **Choices only you can make:** a music service (23), an avatar service (25), and a storage bucket for backups (96: Cloudflare R2 or AWS S3).
4. **A permanent signing key** in the GitHub secrets. Until then every new APK needs the old app uninstalled first, which deletes its projects.
