# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step:** the user tries cutvex-98 on his phone and sends the logo picture. Then fix what he finds, then what is still *Not done* and *Partly done*, then iOS
- **Tests:** `tools/panels_test.py` (typing, captions from real speech, subtitle file, effects, filters, masks, keyframes, remove background, export); `tools/phone_test.py` (every tool once) and `tools/feature_test.py` (the user's list of 24 December, with four videos, preview against export); `tools/check_shaders.py` checks every shader strictly
- **APKs** (need a GitHub sign-in, kept until March 2027): Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-68](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51490484027/artifacts/17728353538), Phase 3 [cutvex-64](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483420013/artifacts/17724899528), Phase 4 [cutvex-66](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483421033/artifacts/17726940717), Phase 5 [cutvex-72](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503705259/artifacts/17733879418), Phase 6 [cutvex-98](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632097) for nearly every phone, and [cutvex-98-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632103) for old ones that refuse the first. Phase 6 contains everything. The APKs of phases 1 to 5 can stay black on phones with a Mali graphics chip (blur.frag); only Phase 6 has the fix
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. The preview was confirmed on the user's phone on 25 December.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the paid AI tools** (folder `backend/`). Any host that runs a Dockerfile works, for example Render, Railway or Fly.io.
   Enter these settings there, never in the app or in this repository:

   | Setting | What for | Where to get it |
   |---|---|---|
   | `APP_TOKEN` | A long password you make up; type the same one in the app | - |
   | `OPENAI_API_KEY` | AI Agent and scripts (16, 20) | platform.openai.com |
   | `FAL_KEY` | AI pictures, videos and stickers (13, 14, 15, 80) | fal.ai |
   | `ELEVENLABS_API_KEY` | Voice cloning (22) | elevenlabs.io |

   The app leads through this step by step, with the cost first: open a project, tap the round AI button, then Server.
   Current models: gpt-6-luna for text (gpt-4o ends on 14 January 2027), minimax/h3-max-turbo for videos, flux/schnell for pictures.
3. **The logo picture.** It was not among the files of 25 December. Run `python3 tools/make_icon.py logo.png` when it arrives: it makes the app icon, the start screen and the home logo.
4. **Choices only you can make:** a music service (23), an avatar service (25), and a storage bucket for backups (96: Cloudflare R2 or AWS S3).
5. **A permanent signing key** in the GitHub secrets. Until then every new APK needs the old app uninstalled first, which deletes its projects.
