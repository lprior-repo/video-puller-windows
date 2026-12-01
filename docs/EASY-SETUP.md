# Video Puller: Easy Setup Guide

Video Puller saves the newest videos from your favourite YouTube channels to
your Windows computer. Jellyfin then plays them like Netflix, with no ads, on
this computer, your TV or your phone. Setup takes about 20 minutes, once.

| Program | What it does |
| --- | --- |
| **Video Puller** | Checks your channels every hour and saves their newest videos. |
| **Jellyfin** | Shows and plays those videos on any screen in your home. |

**You need:** Windows 11 (64-bit), an internet connection, a few GB of free
disk space, and **VideoPuller-Setup.exe** from the
[Releases page](../../../releases/latest) (under *Assets*).

Prefer to be talked through it? Paste the [guided setup prompt](SETUP-PROMPT.md)
into Claude and it walks you through every step, one at a time.

---

## Step 1: Install (about 5 minutes)

1. Download **VideoPuller-Setup.exe** and double-click it.
2. If a blue box says *Windows protected your PC*, click **More info**, then
   **Run anyway**. This appears because the installer is not code-signed.
3. **Where should your videos go?** Leave the suggested folder
   (`Videos\VideoPuller`) and click **Next**.
4. On the next screen, tick these boxes, then click **Next** and **Install**:
    - **Start Video Puller when I sign in**
    - **Install Jellyfin** (only shown if Jellyfin is not installed yet)
    - **Start Jellyfin when I sign in**
5. When asked *Install Jellyfin now?*, click **Yes**. Jellyfin's own installer
   opens:
    - Choose **Basic** and click through with **Next**.
    - If Windows asks *Do you want to allow this app to make changes?*, click **Yes**.
6. Back in Video Puller Setup, click **Finish**. A small Video Puller window
   opens, and the dashboard opens in your browser.

The dashboard is your control panel. Bookmark it: **http://127.0.0.1:8080**

## Step 2: Set up Jellyfin (about 5 minutes)

1. On the dashboard, click **Open Jellyfin** (or go to **http://127.0.0.1:8096**).
2. Pick your language and click **Next**.
3. Create a **username and password**. Write them down:
    - Username: ____________________
    - Password: ____________________
4. On *Set up your media libraries*, click **Add Media Library**:
    - **Content type:** Shows
    - **Display name:** YouTube
    - **Folders:** click **+**. On the Video Puller dashboard, click **Copy path**
      under *Your media library folder*, paste it into the box, and click **OK**.
    - Click **OK** to save the library.
5. Click **Next** through the remaining screens. Leave **Allow remote
   connections** on so your TV and phone can watch.
6. Click **Finish**, then sign in with the username and password from item 3.

The library is empty at first. Videos appear after Step 3.

## Step 3: Add your channels

1. On YouTube, open a channel you like and copy the address from the top of the
   browser. It looks like `https://www.youtube.com/@channelname`. A playlist
   link works too.
2. On the Video Puller dashboard, paste it into **YouTube URL** under
   *Add another channel*.
3. Optional: click **Give it a name** and type a short, plain name, such as
   *Cooking with Ann*.
4. Click **Add channel**. Downloads start by themselves.
5. Repeat for each channel. Start with 2 or 3, and add more once videos arrive.

**What to expect**

- The first check takes **5 to 15 minutes**. Video Puller saves the **5 newest
  videos** from each channel, then checks again every hour on its own.
- While it works, the dashboard shows *Checking channels and downloading
  videos*. New videos appear under **Latest Videos** with their pictures.
- Then open Jellyfin. If the new videos are not there yet, go to
  **Dashboard → Libraries → Scan All Libraries** in Jellyfin.

## Step 4: Watch, and keep the disk tidy

**On this computer:** open Jellyfin, click **YouTube**, pick a channel, click play.

**On your TV or phone:**

1. Install the free **Jellyfin** app (smart-TV app store, Roku, Fire TV, iPhone
   or Android).
2. When it asks for a server, type this computer's address with `:8096` on the
   end, for example `http://192.168.1.50:8096`. To find the address, open
   **Settings → Network & internet → Wi-Fi → (your network) → IPv4 address**.
3. Sign in with your Jellyfin username and password.
4. If Windows asks whether Jellyfin may use the network, click **Allow**
   (private networks).

**Clearing out old videos automatically (optional).** Without this, videos are
kept forever. To keep only recent ones:

1. At the bottom of the dashboard, click **Schedule and advanced options**.
2. Set **Maximum upload age (days)** to the number of days to keep, for example
   **30**, and click **Save Settings**.
3. On the next check, older videos are deleted and are **never downloaded
   again**. New uploads keep arriving.

To keep everything again, set it back to **0**. Deleted videos stay deleted.

## Everyday use

Normally you do nothing. Leave the computer on and signed in, and new videos
show up in Jellyfin within about an hour of being posted.

- **Keep the computer awake** for downloads and TV watching:
  **Settings → System → Power → Screen and sleep**, set *put my device to sleep*
  to **Never** when plugged in. The screen can still turn off.
- **Video Puller** sits as a small icon by the clock. Right-click it to open the
  dashboard, open Jellyfin, or quit.
- **Normal on the dashboard:** *Checking channels and downloading videos* while
  it works, a growing *completed videos* count, and new pictures under
  **Latest Videos**.
- **Updates:** download the newer **VideoPuller-Setup.exe** and run it. Your
  channels, settings and videos are kept.
- **Uninstalling** (Settings → Apps) removes the program but keeps your videos.

## If something looks wrong

| What you see | What to do |
| --- | --- |
| The dashboard page won't open | Click **Video Puller** in the Start menu, wait 30 seconds, then open http://127.0.0.1:8080 again. |
| The Jellyfin page won't open | Click **Jellyfin Server** in the Start menu, wait a minute, then open http://127.0.0.1:8096. |
| No new videos after an hour | Check the channel is listed under *Following* on the dashboard. Click **Check now** if shown. Make sure the computer didn't sleep. |
| Videos are on the dashboard but not in Jellyfin | In Jellyfin: **Dashboard → Libraries → Scan All Libraries**. |
| TV or phone can't find the server | Use the computer's address with `:8096` (Step 4), and make sure both are on the same Wi-Fi. |
| *Downloads paused, low disk space* | Delete videos you don't need, or set a **Maximum upload age** (Step 4). |
| One channel shows an error | Check its address opens on YouTube. Private or members-only videos can't be saved. |
| Anything else | Use the help prompt below, or ask whoever set this up for you. |

## Help prompt for Claude (or any AI assistant)

If something goes wrong, open Claude (claude.ai or the Claude app), copy
everything in the box below, fill in the last line, and send it:

```text
I'm using "Video Puller" on my Windows 11 computer. It downloads YouTube channels into
C:\Users\<me>\Videos\VideoPuller\library, and I watch them in Jellyfin
(http://127.0.0.1:8096). The Video Puller dashboard is http://127.0.0.1:8080, and its
settings and logs are in %LOCALAPPDATA%\VideoPuller\state (logs\desktop.log).
I am not technical: please give me one simple step at a time, tell me exactly what to
click, and ask me to describe or screenshot what I see before the next step.
Do not ask me to delete anything in the VideoPuller folders unless it is really needed.

My problem is: ...
```

## What was tested before release (30 Nov 2026)

The same installer was installed and run end to end on Windows 11 by the Gleam
lifecycle acceptance test (`test/acceptance/windows/lifecycle.gleam`):

- it downloaded a real YouTube playlist;
- Jellyfin played the videos, both as a direct stream and as an HLS (TV) stream;
- watched videos and videos past the age limit were deleted and did not come back;
- upgrading over a running copy kept every setting and channel;
- uninstalling removed the program and kept the videos.
