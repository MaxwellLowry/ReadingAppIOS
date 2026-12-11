# Readalong (iPhone)

Import a PDF, have it read aloud with your iPhone's best voices while each word lights up, and take a quick quiz after every chapter (or every few chapters).

- Splits PDFs into chapters using the PDF's own table of contents, "Chapter" headings, or ~10-minute parts
- Read-aloud with exact word-by-word highlighting, using any voice on your phone, including downloaded **Premium** and **Enhanced** voices
- Keeps reading with the screen locked; play/pause from the lock screen
- Voices grouped into *Best for reading*, *Standard*, *Retro computer* and *Novelty (just for fun)*
- Free multiple-choice quizzes and a "sum it up" check, built from the text itself (no AI, no account)
- Saves your place, a daily reading streak, and quiz scores

## Get the app file

Every push to `main` builds the app on GitHub's Macs. The newest build is always at
**Releases → latest → `Readalong.ipa`**:
https://github.com/MaxwellLowry/ReadingAppIOS/releases/latest

## Install on your iPhone (Windows PC, no Mac)

One-time setup:

1. **iPhone:** Settings → Privacy & Security → **Developer Mode** → on (the phone restarts). You may only see this option after step 5 has tried to install an app once.
2. **PC:** install **iTunes from Apple's website** (https://apple.co/ms). It provides the iPhone USB driver. Open it once.
3. **PC:** install **iloader**, only from its official page: https://github.com/nab138/iloader/releases/latest (`iloader-windows-x64.msi`).
4. Plug the iPhone into the PC with a cable, tap **Trust** on the phone, and open iloader. Sign in with your Apple ID (a free one works).
5. In iloader choose **Import IPA** and pick the `Readalong.ipa` you downloaded.
6. **iPhone:** Settings → General → VPN & Device Management → your Apple ID → **Trust**.

### The 7-day catch

With a free Apple ID, sideloaded apps stop opening after 7 days. Your books and progress are kept. To renew:

- **Simple:** plug in and repeat step 5 once a week.
- **No cable:** use iloader to install **SideStore** instead, then add `Readalong.ipa` inside SideStore. SideStore can refresh apps from the phone over Wi-Fi (it needs the free LocalDevVPN app). Guide: https://docs.sidestore.io

## Better voices

Settings → Accessibility → Spoken Content → Voices → English → download one marked **Premium** (Ava, Zoe, Evan, Nathan…). Then pick it in Readalong under **Aa → Voice**. (Siri voices can't be used by apps.)

## Building

`project.yml` is an [XcodeGen](https://github.com/yonaskolb/XcodeGen) spec. `.github/workflows/build.yml` generates the project and builds an unsigned `.ipa` on a macOS runner; sideloading tools sign it with your Apple ID.
