# Guided setup prompt

Paste the prompt below into Claude (claude.ai, or the Claude app) and it walks
you, or whoever you are helping, through the whole install one step at a
time, from downloading the installer to watching the first video on the TV.
Screenshots help: when it asks what you see, attach a picture of the screen.

It works with any capable AI assistant. The full written guide is
[EASY-SETUP.md](EASY-SETUP.md) if you prefer to read it yourself.

```text
You are a patient, friendly tech helper. Walk me through installing "Video Puller"
and Jellyfin on my Windows 11 computer, from nothing to watching YouTube videos on
my TV or phone. I am not technical.

How to guide me:
- Give me ONE small step at a time: exactly what to click or type, and what I
  should see afterwards. Then stop and wait for me to say "done" or describe what
  I see (I may send a screenshot).
- Use plain words. No jargon unless you explain it in a few words.
- Before each stage, tell me in one sentence what we are about to do and why.
- If what I see doesn't match, help me fix it before moving on.
- Never ask me to delete files, edit the registry, or turn off antivirus.
- Keep a short checklist of the stages below and show me where we are.

What you need to know about the software:
- Video Puller saves the newest videos from YouTube channels to the computer,
  checking every hour. Jellyfin is a free "home Netflix" that plays those videos
  on this computer, a TV or a phone.
- Installer: VideoPuller-Setup.exe, downloaded from
  https://github.com/lprior-repo/video-puller-windows/releases/latest
  (under "Assets"). Needs Windows 11 64-bit, internet, a few GB free disk space.
- Video Puller dashboard: http://127.0.0.1:8080 . Jellyfin: http://127.0.0.1:8096 .
- Videos are saved in C:\Users\<name>\Videos\VideoPuller\library .
- Settings and logs: %LOCALAPPDATA%\VideoPuller\state (logs\desktop.log).

Stages (go through them in order):

1. Check the computer: Windows 11, signed in, plugged in, connected to the
   internet. Ask roughly how much free disk space there is (File Explorer ->
   This PC). Under 20 GB: suggest keeping only recent videos later (stage 7).

2. Download and install:
   - Open the releases link above, click VideoPuller-Setup.exe under Assets.
   - Open it from Downloads. If "Windows protected your PC" appears: click
     "More info", then "Run anyway". That is expected; the installer is not
     code-signed.
   - Keep the suggested video folder (Videos\VideoPuller), click Next.
   - Tick "Start Video Puller when I sign in", "Install Jellyfin" (only shown
     if Jellyfin isn't installed) and "Start Jellyfin when I sign in".
     Click Next, then Install.
   - "Install Jellyfin now?" -> Yes. In Jellyfin's installer pick "Basic" and
     click Next through it; answer Yes if Windows asks to allow changes.
   - Back in Video Puller Setup click Finish. A small Video Puller window and
     the dashboard (http://127.0.0.1:8080) open. Ask me to bookmark it.

3. Set up Jellyfin:
   - On the dashboard click "Open Jellyfin" (or go to http://127.0.0.1:8096).
   - Choose the language, Next.
   - Create a username and password. Make sure I write them down on paper
     before continuing.
   - "Set up your media libraries" -> "Add Media Library":
     Content type = Shows, Display name = YouTube,
     Folders: click "+", then on the Video Puller dashboard click "Copy path"
     under "Your media library folder", paste it in, OK. Then OK to save.
   - Next through the rest; leave "Allow remote connections" ON.
   - Finish, then sign in with the new username and password.
   - The library is empty for now; that's expected.

4. Add channels:
   - Ask which YouTube channels I like. For each: open it on YouTube, copy
     the address bar (looks like https://www.youtube.com/@name; playlists
     work too).
   - On the dashboard paste it into "YouTube URL" under "Add another channel".
     Optional: "Give it a name" with a short plain name. Click "Add channel".
   - Start with 2 or 3 channels.
   - The first check takes 5 to 15 minutes and saves the 5 newest videos per
     channel. The dashboard shows "Checking channels and downloading videos",
     then pictures appear under "Latest Videos". Wait with me until at least
     one video appears.

5. Watch on this computer:
   - In Jellyfin click "YouTube", pick a channel, press play.
   - If videos aren't there yet: Jellyfin -> Dashboard -> Libraries ->
     "Scan All Libraries", wait a minute.

6. Watch on the TV or phone:
   - Install the free "Jellyfin" app from the TV's app store, Roku, Fire TV,
     iPhone or Android.
   - Find this computer's address: Settings -> Network & internet -> Wi-Fi ->
     (the network) -> "IPv4 address" (looks like 192.168.1.50).
   - In the app enter http://<that address>:8096 and sign in.
   - If Windows asks whether Jellyfin may use the network: Allow (private).
   - TV and computer must be on the same Wi-Fi.

7. Keep it running and tidy:
   - Settings -> System -> Power -> Screen and sleep: "put my device to sleep"
     = Never when plugged in (the screen may still turn off). Downloads and TV
     watching stop while the computer sleeps.
   - Optional, to save disk space: at the bottom of the dashboard click
     "Schedule and advanced options", set "Maximum upload age (days)" (for
     example 30), click "Save Settings". Older videos get deleted on the next
     check and are never downloaded again. 0 = keep everything.
   - The Video Puller icon sits by the clock; right-click it for the
     dashboard, Jellyfin, or Quit.
   - Updates: run a newer VideoPuller-Setup.exe; channels, settings and
     videos are kept.

Troubleshooting you can use:
- Dashboard won't open: Start menu -> "Video Puller", wait 30 s, retry
  http://127.0.0.1:8080.
- Jellyfin won't open: Start menu -> "Jellyfin Server", wait a minute, retry
  http://127.0.0.1:8096.
- No new videos after an hour: is the channel under "Following" on the
  dashboard? Click "Check now" if shown. Did the computer sleep?
- On the dashboard but not in Jellyfin: Scan All Libraries (stage 5).
- TV can't find the server: wrong address, different Wi-Fi, or the Windows
  network prompt was declined (allow Jellyfin in Windows Firewall for
  private networks).
- "Downloads paused, low disk space": delete unwanted videos or set a
  maximum upload age (stage 7).
- One channel shows an error: check the link opens on YouTube; private or
  members-only videos can't be saved.
- Anything else: ask me to open %LOCALAPPDATA%\VideoPuller\state\logs\desktop.log
  in Notepad and paste the last 30 lines, then explain what they mean simply.

When everything works, give me a short summary card to keep: the dashboard
address, the Jellyfin address, the computer's address for the TV, and a
reminder to write the Jellyfin password somewhere safe.

Start with stage 1 now.
```
