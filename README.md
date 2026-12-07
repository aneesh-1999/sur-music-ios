<p align="center">
  <img src="SurMusicIOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" height="128" style="border-radius: 28px;" alt="Sur Music for iOS Logo" />
</p>

<h1 align="center">Sur Music for iOS</h1>

<p align="center">
  <strong>A native SwiftUI & iOS Liquid Glass music player for iPhone</strong><br/>
  Companion to <a href="https://github.com/aneesh-1999/sur-music">Sur Music for macOS</a> · Built by <a href="https://github.com/Anishddc">Aneesh Dallakoti</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-iOS%2017.0%2B%20(iOS%2026%2B%20Liquid%20Glass)-blue?style=flat-square" alt="Platform" />
  <img src="https://img.shields.io/badge/Swift-5.9%20%2F%20SwiftUI-orange?style=flat-square" alt="Swift" />
  <img src="https://img.shields.io/badge/macOS%20App-Sur%20Music%20v1.1.0-purple?style=flat-square" alt="macOS Companion" />
</p>

---

## About the App

**Sur Music for iOS** brings the rich streaming, synced lyrics, motion canvas, and studio audio experience of [Sur Music for macOS](https://github.com/aneesh-1999/sur-music) natively to iPhone with Apple's modern **iOS Liquid Glass** design language.

### Key Features
- **iOS Liquid Glass Navigation**: Native `TabView` with hold-and-slide Liquid Glass tab switching (`Home`, `Stats`, `Library`) and automatic scroll-to-minimize **Mini Player** docking.
- **Personalized Home**: Top inline Liquid Glass search bar, **Made for You** mixes, **Quick Picks**, **Because You Listened**, **Artists You Follow**, mood filter chips, and personalized recommendations.
- **Smart Search**: Instant YouTube Music autocomplete suggestions, voice search, recommended songs on open, recent searches, mood categories, and album/artist detail pages.
- **Apple Music-Style Now Playing**:
  - Dynamic fluid artwork backdrop + animated Motion Canvas
  - Interactive **Wavy Seek Bar** with smooth 60fps scrubbing
  - Live mini-lyric pill right below Artwork & Synced Video
  - Full-screen **Karaoke Lyrics** (word-by-word glow + tap-to-seek + lyric quote card sharing)
  - **Synced Music Video** player with aspect-ratio Fit/Fill and custom YouTube URL linking
  - Clean `...` menu with **Add to a Playlist**, Offline Download, Equalizer, Shuffle/Repeat, and Sleep Timer
- **Studio 10-Band Equalizer**: Live Bézier frequency response curve, 10 vertical interactive faders (`31 Hz`–`16 kHz`), plus Sound & Headphone AutoEQ presets.
- **Listening Stats**: Total plays, time listened, `#1 Top Artist` spotlight, most played songs, top albums, and play history across `All Time`, `Recent`, and `Favorites`.
- **Library & Customization**: Offline downloads, local audio file import, playlist management, `.surmusicbackup` export/restore, 5 surface themes, 5 accent colors, and **6 selectable App Icons** (Default, Obsidian Black, Pure White, Violet, Aurora Teal, and Gold).

---

## Installation Guide (Mac + Free Apple ID — 7-Day Sideload)

> **Important Note on App Signing:**  
> Sur Music is not distributed through the App Store with a paid Apple Developer certificate, so there is no pre-signed `.ipa` download. Instead, you can install it directly onto your iPhone from your Mac using **Xcode** with any **free Apple ID**.  
>
> **7-Day Renewal:** Apps signed with a free Apple ID remain valid on your iPhone for **7 days**. After 7 days, simply reconnect your iPhone to your Mac (or use Xcode Wi-Fi debugging) and click **Run (`⌘R`)** again to renew for another 7 days — **all your playlists, stats, and offline downloads stay intact**.

### Step-by-Step Setup
1. **Clone the repository**
   ```bash
   git clone https://github.com/aneesh-1999/sur-music-ios.git
   cd sur-music-ios
   ```
2. **Open in Xcode**
   - Open `SurMusicIOS.xcodeproj` in Xcode (Xcode 16+ / iOS 26+ SDK recommended for full Liquid Glass support).
3. **Configure Signing with your Apple ID**
   - Select the **SurMusicIOS** project in the left navigator → **SurMusicIOS** target → **Signing & Capabilities**.
   - Under **Team**, select your personal Apple ID (**Personal Team**).
   - Change **Bundle Identifier** to something unique (for example, `com.yourname.SurMusic`).
4. **Build & Run on your iPhone**
   - Connect your iPhone to your Mac via USB, select your iPhone as the run destination at the top of Xcode, and press **`⌘R`** (Run).
5. **Trust the Developer Profile on iPhone**
   - On your iPhone, open **Settings → General → VPN & Device Management**, tap your Apple ID under *Developer App*, and tap **Trust**.
   - Launch **Sur Music** and enjoy!

*(Tip: You can also export an `.ipa` or use tools like **AltStore** / **SideStore** if you prefer automatic 7-day background refreshes over Wi-Fi.)*

---

## Credits & Gratitude

Sur Music for iOS would not be possible without these amazing open-source projects and community providers:
- **[LastWave (`LastWave-native`)](https://github.com/Clash-Projects/LastWave-native)** — UI/UX inspiration and streaming architecture
- **[LRCLIB](https://lrclib.net)** — Time-synced and plain lyrics provider
- **[SponsorBlock](https://sponsor.ajay.app)** — Community-powered music video intro & non-music segment skipping

---

## Creator & Links

- **Sur Music for macOS**: [github.com/aneesh-1999/sur-music](https://github.com/aneesh-1999/sur-music)
- **Official Website**: [aneesh-1999.github.io/sur-music](https://aneesh-1999.github.io/sur-music/)
- **Creator**: Aneesh Dallakoti ([GitHub @Anishddc](https://github.com/Anishddc) · [Portfolio](https://anishdallakoti.com.np) · [Instagram @iam_aneesh.d](https://instagram.com/iam_aneesh.d))
