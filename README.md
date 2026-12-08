<div align="center">
  <img src="assets/ios-banner.jpg" width="100%" alt="Sur Music for iOS Banner" />
  <br/><br/>
  <img src="SurMusicIOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="118" height="118" alt="Sur Music for iOS Logo" />

  <h1>Sur Music for iOS</h1>

  <p>
    <strong>Native SwiftUI &amp; iOS Liquid Glass Music Player for iPhone</strong><br/>
    Stream music, sing along with word-by-word karaoke lyrics, watch synced music videos, and track your listening stats.<br/>
    Companion to <a href="https://github.com/aneesh-1999/sur-music"><strong>Sur Music for macOS</strong></a>
  </p>

  <p>
    <a href="https://developer.apple.com/ios/"><img src="https://img.shields.io/badge/iOS-17.0%2B%20%7C%20iOS%2026%2B%20Liquid%20Glass-007AFF?style=for-the-badge&logo=apple&logoColor=white" alt="iOS" /></a>
    <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-5.9%20%2F%20SwiftUI-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="SwiftUI" /></a>
    <a href="https://github.com/aneesh-1999/sur-music"><img src="https://img.shields.io/badge/macOS-Sur%20Music%20v1.3.0-7C5CFF?style=for-the-badge&logo=apple&logoColor=white" alt="Sur Music macOS" /></a>
  </p>
</div>

---

## Screenshots

<div align="center">
  <table>
    <tr>
      <td align="center" width="25%">
        <img src="SurMusicIOS/App%20Screen/Home.PNG" width="210" alt="Home" /><br/>
        <sub><strong>Personalized Home</strong></sub>
      </td>
      <td align="center" width="25%">
        <img src="SurMusicIOS/App%20Screen/Now%20Playing.PNG" width="210" alt="Now Playing" /><br/>
        <sub><strong>Liquid Glass Now Playing</strong></sub>
      </td>
      <td align="center" width="25%">
        <img src="SurMusicIOS/App%20Screen/Lyric.PNG" width="210" alt="Karaoke Lyrics" /><br/>
        <sub><strong>Karaoke Lyrics</strong></sub>
      </td>
      <td align="center" width="25%">
        <img src="SurMusicIOS/App%20Screen/Video%20player.PNG" width="210" alt="Synced Video Player" /><br/>
        <sub><strong>Synced Music Video</strong></sub>
      </td>
    </tr>
  </table>

  <table>
    <tr>
      <td align="center" width="33%">
        <img src="SurMusicIOS/App%20Screen/Libary.PNG" width="210" alt="Library" /><br/>
        <sub><strong>Liquid Glass Library</strong></sub>
      </td>
      <td align="center" width="33%">
        <img src="SurMusicIOS/App%20Screen/Stats.PNG" width="210" alt="Listening Stats" /><br/>
        <sub><strong>Listening Stats</strong></sub>
      </td>
      <td align="center" width="33%">
        <img src="SurMusicIOS/App%20Screen/Setting.PNG" width="210" alt="Account & Settings" /><br/>
        <sub><strong>Account &amp; Settings</strong></sub>
      </td>
    </tr>
  </table>
</div>

---

## Features

| Experience | What's Included |
| :--- | :--- |
| **iOS Liquid Glass UI** | Native iOS 26+ `TabView` with hold-and-slide Liquid Glass tab switching (`Home`, `Stats`, `Library`) and scroll-to-minimize **Mini Player** docking. |
| **Personalized Home** | Inline Liquid Glass Search bar, **Made for You** mixes, **Quick Picks**, **Because You Listened**, **Artists You Follow**, and mood filter chips. |
| **Smart Search** | Live YouTube Music autocomplete, voice search, recommended songs on open, recent searches, mood genres, and artist/album pages. |
| **Apple Music Now Playing** | Fluid artwork backdrop, Motion Canvas, Wavy Seek Bar, live mini-lyric pill under Artwork & Video, full-screen Karaoke Lyrics, **Add to a Playlist**, Offline Download, and Lock Screen / Dynamic Island / Apple Watch artwork. |
| **Synced Music Video** | Automatic music video matching with dynamic aspect-ratio Fit/Fill toggle and custom YouTube URL / Video ID linking per track. |
| **Studio 10-Band Equalizer** | Live Bézier frequency response curve, 10 vertical interactive faders (`31 Hz`–`16 kHz`), plus Sound & Headphone AutoEQ presets. |
| **Listening Stats** | Total plays, listening time, `#1 Top Artist` spotlight, most played songs, top albums, and recent play history (`All Time`, `Recent`, `Favorites`). |
| **Customization & Backup** | 5 surface themes, 5 accent colors, **6 selectable App Icons** (Default, Obsidian, Pure White, Violet, Aurora, Gold), local audio import, and `.surmusicbackup` export/restore. |

---

## Installation (Mac + Free Apple ID — 7-Day Sideload)

> **Why isn't there a pre-signed `.ipa` download?**  
> Sur Music for iOS is open-source and does not use a paid Apple Developer Program certificate, so we do not distribute a signed App Store or Enterprise `.ipa`. Instead, you can build and install it directly onto your iPhone from your Mac using **Xcode** with any **free Apple ID**.
>
> **7-Day Renewal:** Apps signed with a free Apple ID remain active on your iPhone for **7 days**. After 7 days, simply reconnect your iPhone to your Mac (or use Xcode Wi-Fi debugging) and press **Run (`⌘R`)** again to refresh for another 7 days — **all your playlists, stats, and offline downloads stay intact**.

### Step-by-Step Setup

1. **Clone the repository**
   ```bash
   git clone https://github.com/aneesh-1999/sur-music-ios.git
   cd sur-music-ios
   ```
2. **Open in Xcode**
   - Open `SurMusicIOS.xcodeproj` in Xcode (Xcode 16+ / iOS 26+ SDK recommended for full Liquid Glass support).
3. **Select Your Free Apple ID Team**
   - In Xcode, select the **SurMusicIOS** project → **SurMusicIOS** target → **Signing & Capabilities**.
   - Choose your personal Apple ID under **Team** (**Personal Team**).
   - Set a unique **Bundle Identifier** (e.g., `com.yourname.SurMusic`).
4. **Install on Your iPhone**
   - Connect your iPhone via USB, select your iPhone in Xcode's device selector, and press **`⌘R`**.
5. **Trust Developer Profile on iPhone**
   - On your iPhone, go to **Settings → General → VPN & Device Management**, tap your Apple ID under *Developer App*, and tap **Trust**.
   - Open **Sur Music** and enjoy!

*(Optional: You can also use **AltStore** or **SideStore** if you prefer wireless 7-day refreshes without plugging into your Mac every week.)*

---

## Credits & Gratitude

Sur Music for iOS would not be possible without these open-source projects and community providers:
- **[LastWave (`LastWave-native`)](https://github.com/Clash-Projects/LastWave-native)** — UI/UX inspiration and streaming architecture
- **[LRCLIB](https://lrclib.net)** — Time-synced and plain lyrics provider
- **[SponsorBlock](https://sponsor.ajay.app)** — Community-powered music video intro & non-music segment skipping

---

## Creator & Ecosystem

- **Sur Music for macOS**: [github.com/aneesh-1999/sur-music](https://github.com/aneesh-1999/sur-music)
- **Official Website**: [aneesh-1999.github.io/sur-music](https://aneesh-1999.github.io/sur-music/)
- **Creator**: **Aneesh Dallakoti** — [GitHub @Anishddc](https://github.com/Anishddc) · [Portfolio](https://anishdallakoti.com.np) · [Instagram @iam_aneesh.d](https://instagram.com/iam_aneesh.d)
