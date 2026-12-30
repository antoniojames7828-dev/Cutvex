# Before Cutvex goes into an app store

Nothing here has been published. This list was checked on 30 December 2026; shops change their rules.

## Ready in the code

| What | State |
|---|---|
| Permanent signing key | The page `/signing-key` on your server makes it in your browser. The build uses it from the GitHub secrets `STORE_KEY` and `STORE_KEY_PASSWORD`. It is never in the repository |
| Shop version (.aab) | Built when a commit message says `[store]`. Name `com.cutvex.editor`, made for Android 16. The owner confirmed this name on 30 December 2026. It can never be changed after the first upload |
| Signing in and limits for the AI | On the server, with a share for each account and a limit for all together. Accounts can be deleted in the app |
| Privacy page and page for deleting an account | `/privacy` and `/delete-account` on your server. They appear when `OWNER_NAME` and `CONTACT_EMAIL` are set there. Let somebody who knows the law read them |

## What you have to do for Google Play

1. **Developer account.** 25 dollars once, with a bank card, and an identity document. A personal account shows your name; one that earns money also shows your address.
2. **A test with 12 people for 14 days** without a break, if the account is personal and new. Only then can you ask for the public release.
3. **Google Play keeps the final key.** Accept Play App Signing. Your own key is then the upload key, and it can be replaced if you lose it.
4. **Forms:** data safety, content rating, target age, ads (none), access to the app for the testers of Google (a test account for the AI).
5. **Photo and video permission.** Cutvex asks for access to all videos and photos. Google allows that only for apps that need it all the time; a video editor can explain this in a form. If Google says no, the app has to use only Android's own picker, which is already built in.
6. **Shop page:** a short and a long text, an icon of 512 x 512, a picture of 1024 x 500, at least two screenshots, and an e-mail address.
7. **AI content:** Google wants a way to report bad AI results inside the app. It is built: AI, the gear, **Report a bad AI result**. You must read the reports; they lie in your cloud storage under `reports`.

## Decide before other people use the AI

- **Google's free Gemini plan** is only for your own use in Europe. For the public you need Google's paid plan (bank card) or another model. Until then keep `OPEN_TO_ALL` off: only the people in `TESTERS` get in.
- **Cloudflare** gives about 170 pictures a day for everybody together.
- **Render's free server** sleeps after 15 minutes. The first request then takes about a minute. A server that stays awake costs money each month.
- **Cloud room:** 10 GB free for everybody together. Large videos fill that quickly.

## Also open

- Sound effects, songs, fonts and preview photos: `mobile/assets` holds the licences. The text recognition model is MIT, the voice detector MIT.
- The name Cutvex: look whether somebody has registered it as a trade mark.
- iPhone: not started. It needs a Mac and Apple's account, 99 dollars a year.
