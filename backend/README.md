# Set up your Cutvex server, step by step

The app works without this. You need the server only for the AI Agent and for AI pictures, videos and scripts.
Your keys stay on the server. Never type them into the app, into this repository or into a chat.

**Cost:** nothing. Checked on 26 December 2026.

1. **Key.** Open <https://aistudio.google.com/apikey> and copy your key. Do not turn on billing.
2. **Password.** Make one up: at least 10 letters and numbers. Write it down.
3. **Server.** Open <https://render.com/deploy?repo=https://github.com/antoniojames7828-dev/Cutvex/tree/phase-6> and sign in with GitHub.
   Render shows two empty boxes. Paste your Google key at `GEMINI_API_KEY` and your password at `APP_TOKEN`. Then press the button to deploy.
4. **Address.** After a few minutes the service is *Live*. Copy its address, which ends with `onrender.com`.
5. **App.** On the first screen tap the scissors logo seven times quickly: the hidden owner page opens. Type the address and the password, tap **Connect**, then **Test connection**.

The free server falls asleep after 15 minutes without use. The next request then takes about a minute.

## More free models (optional)

In Render open your service, then **Environment**, **Add Environment Variable**. One account for each company.

| Setting | Where to get it | Free today | Good to know |
|---|---|---|---|
| `GROQ_API_KEY` | <https://console.groq.com/keys> | 100 requests a day | only short projects fit; its terms say not for consumer use |
| `SAMBANOVA_API_KEY` | <https://cloud.sambanova.ai/apis> | 20 requests a day | for trying out |
| `OPENROUTER_API_KEY` | <https://openrouter.ai/keys> | 50 requests a day | the model changes; some may keep what is sent |

The server asks Google first. When its free limit is used up, it goes to the next one and tells you which one answered.
After the reset it asks Google again.

## Pictures, stickers, moving pictures: Cloudflare (free, no bank card)

1. Open <https://dash.cloudflare.com/sign-up/workers-and-pages> and make a free account.
2. In the menu open **Workers AI**, then **Use REST API**.
3. Choose **Create a Workers AI API Token**, then **Create API Token**, then **Copy API Token**.
4. In Render: your service, **Environment**, add `CLOUDFLARE_API_TOKEN` and paste it.
5. On the same Cloudflare page copy the **Account ID**. In Render add `CLOUDFLARE_ACCOUNT_ID` and paste it. Save.
6. **Test connection** on the owner page says which of the two is wrong and why. It never shows a value.

## B-roll: Pixabay (free, no bank card)

1. Open <https://pixabay.com/api/docs/> and make a free account.
2. The same page now shows your key next to the word **key**. Copy it.
3. In Render add `PIXABAY_API_KEY` and paste it. Save.

Pexels gives out no new keys at the moment. If you already have one, `PEXELS_API_KEY` works instead.

## Cloud backup: Backblaze B2 (10 GB free, no bank card for a private bucket)

1. Open <https://www.backblaze.com/sign-up/cloud-storage> and make a free account. Take a region in Europe if you are asked.
2. **Buckets**, **Create a Bucket**. Give it a name nobody else has, for example `cutvex-` and some letters. Leave it **Private**.
3. On the bucket choose **Lifecycle Settings**, then **Keep only the last version of the file**. Otherwise deleted backups go on taking room.
4. Copy the **Endpoint** of the bucket. It looks like `s3.eu-central-003.backblazeb2.com`.
5. **Application Keys**, **Add a New Application Key**. Choose only your bucket, **Read and Write**. Copy the two values. The second one is shown only once.
6. In Render add four settings and save:

   | Setting | What to paste |
   |---|---|
   | `CLOUD_ENDPOINT` | the Endpoint |
   | `CLOUD_BUCKET` | the name of the bucket |
   | `CLOUD_KEY_ID` | keyID |
   | `CLOUD_KEY` | applicationKey |

The same storage keeps the counts of the day, so that the limits survive when the free server falls asleep.

After each change: in the app open the hidden owner page (seven quick taps on the logo), **Test connection**. It says what works.

## Signing in with Google (only needed before other people use the app; no bank card)

1. Open <https://console.cloud.google.com/auth/clients>, make a project called Cutvex and fill in the app name and your e-mail address. Choose **External**.
2. **Create client**, type **Web application**. Under **Authorised redirect URIs** add `https://YOUR-SERVER.onrender.com/v1/signin/done`.
3. In Render add `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` from that page.
4. Add `SESSION_SECRET`: any 30 letters and numbers. Changing it signs everybody out.
5. Add `TESTERS`: the e-mail addresses that may sign in, with commas between them. Nobody else gets in.
   `OPEN_TO_ALL` with the value `yes` opens the server for everybody. Do that only with models whose terms allow it, see below.

| Limit | Setting | Normal |
|---|---|---|
| AI requests, pictures, footage searches a day for each account | `ACCOUNT_REQUESTS_A_DAY`, `ACCOUNT_PICTURES_A_DAY`, `ACCOUNT_SEARCHES_A_DAY` | 20, 10, 60 |
| The same for the owner's phones | `USER_REQUESTS_A_DAY`, `USER_PICTURES_A_DAY`, `USER_SEARCHES_A_DAY` | 60, 40, 300 |
| Everybody together | `ALL_REQUESTS_A_DAY`, `ALL_PICTURES_A_DAY`, `ALL_SEARCHES_A_DAY` | 600, 160, 4000 |
| Cloud room for each account, for the owner, in MB | `CLOUD_MB_ACCOUNT`, `CLOUD_MB_OWNER` | 500, 9500 |

## The permanent key of the app

Open `https://YOUR-SERVER.onrender.com/signing-key` in Chrome and follow the page. It makes the key inside your browser and sends nothing.

**Before other people use your app:** Google allows its free plan in Europe only for your own use, and Groq's plan is not for consumer use.
For a public app you need Google's paid plan or other models.

## Change the models

Edit `models.json`: names, prices, order, and `"locked"`. The app reads the list from the server, so it needs no new APK.
Paid models are locked there, and the server refuses them whatever the app sends.

To test: `pip install -r requirements.txt pytest && python -m pytest -q`.
