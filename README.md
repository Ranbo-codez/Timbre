<p align="center">
  <img src="docs/icon.png" width="132" alt="Timbre app icon: seven glowing bars running through the colours of the spectrum, on a deep blue glass tile with faint sound rings">
</p>

<h1 align="center">Timbre</h1>

<p align="center">
  <b>Every sound setting on your Mac, one click away.</b><br>
  A native menu-bar panel with a volume for every app, your outputs and microphones ranked in the order you want them,<br>
  one shortcut to mute every mic, and Audio MIDI Setup's settings without the hunt. Play to several speakers at once,<br>
  see your AirPods' battery and switch their noise control, shape the sound with a 10-band equalizer and effects, and<br>
  hear Spatial Audio on any headphones. Volume keys work on HDMI and DisplayPort speakers too.<br>
  It can even look like any Mac since 1984.
</p>

<p align="center">
  <img alt="macOS 14.2 or later" src="https://img.shields.io/badge/macOS-14.2%2B-1f6feb">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-native-8250df">
  <img alt="Swift and SwiftUI" src="https://img.shields.io/badge/Swift-SwiftUI-f05138">
  <img alt="Network: update checks only, and you can turn them off" src="https://img.shields.io/badge/network-update%20checks%20only-2da44e">
  <img alt="Licence: PolyForm Noncommercial" src="https://img.shields.io/badge/licence-PolyForm%20NC-6e7781">
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download</b></a> &nbsp;·&nbsp;
  <a href="#-security-first"><b>Security</b></a> &nbsp;·&nbsp;
  <a href="#build-it-yourself-fully-offline"><b>Build it yourself</b></a> &nbsp;·&nbsp;
  <a href="#privacy"><b>Privacy</b></a>
</p>

<p align="center">
  <img src="docs/hero.png" width="880" alt="The Timbre panel open under its menu-bar icon: AirPods Pro volume with each bud's and the case's battery, Noise Control buttons with Adaptive on, Equalizer and Spatial Audio buttons switched on, Music and Safari each with its own volume slider, and the list of outputs">
</p>

---

Control Center's Sound module gives you a volume slider and a list of outputs. Everything else is in
System Settings, in Audio MIDI Setup, or not on a Mac at all: a volume for each app, keeping your desk mic
when AirPods connect, muting every mic at once, playing to two speakers at once, an equalizer, the volume of
a monitor's speakers, Spatial Audio for headphones that aren't AirPods.

**Timbre puts all of it in one panel that looks and feels like it shipped with macOS.** It's Liquid Glass on
macOS 26 and later. It opens instantly, closes when you click away, and uses about **26 MB of memory and 0% CPU**
while it waits in the menu bar.

## 🔒 Security first

An app that processes what you're listening to should earn your trust, so you don't have to take any of it
on faith:

- **Every line is here.** About 10,200 lines of Swift and one build script. No dependencies, no package
  manager, no binary files: even the icon is drawn in code.
- **Don't want the DMG? Build it yourself, offline.** Download the source, then one command builds the app
  on your own Mac. Apart from Apple's Command Line Tools (a one-time install from Apple), the build needs no
  internet at all. You can prove it: this builds Timbre with macOS's sandbox blocking every network
  connection, and it still works.

  ```bash
  sandbox-exec -p '(version 1)(allow default)(deny network*)' ./build.sh --install
  ```

  [Step-by-step instructions.](#build-it-yourself-fully-offline)
- **Your sound never leaves your Mac.** Effects run in memory, as the sound plays. Nothing is recorded,
  nothing is written to disk, nothing is sent anywhere. [Privacy](#privacy)
- **One connection, and you can switch it off.** Timbre's only network use is the update check, to GitHub.
  It sends nothing about you. Turn it off and Timbre never connects to anything.
- **Updates are signed.** Timbre installs a new version only if it's signed with Timbre's release key, and
  it deletes anything that fails. [How updates are checked](#-updates)
- **No password, ever.** Timbre installs no helper, no driver and no system extension.
- **Timbre never sees what you type.** For the volume keys it asks macOS only for special keys (volume,
  brightness, media), never key presses. [How](#permissions)
- **Permissions only when you use the feature.** No microphone (muting, ranking and combining microphones need no permission: Timbre never listens to
them), no Screen Recording, no Input Monitoring,
  no Full Disk Access. [Permissions](#permissions)
- **Found a problem?** Report it privately through [Security › Report a vulnerability](../../security).

## What's inside

### 🔊 Switch in one click. Or play everywhere.

<p align="center"><img src="docs/outputs.png" width="880" alt="Timbre playing to AirPods Pro and a Horizon 27 4K monitor at once: one main volume slider, a slider for each, and both ticked in the output list"></p>

Click an output to switch to it. Tick a second one and Timbre plays to both at once, kept in time, each with
its own volume under the main slider. Untick it and you're back to one. Microphones get the same list and
their own input level. Each output's page shows its sample rate (and lets you change it), bit depth and
latency.

### 🎛️ A volume for every app

<p align="center"><img src="docs/apps.png" width="880" alt="Timbre's Apps page: FaceTime at 100%, Music at 80% and Safari at 45%, each playing, Podcasts muted with a red badge on its icon, and TV at 100%"></p>

Turn the browser down under your music, or mute one app and leave the rest. The home page shows the apps
playing now, each with its own slider; **Apps** lists every open app that uses sound. Click an app's icon to
mute it. Each app keeps its volume, even after it quits, until you change it or click **Set Every App to Full
Volume**. Your Mac's own volume still sets the level for everything.

It's built on macOS's own audio taps (macOS 14.2 and later), so there's no driver to install and no
password. Apps are grouped as you know them: a browser's or Discord's helper processes count as the app.
While every app is at full volume, nothing runs.

### 🥇 Your devices, in the order you want them

<p align="center"><img src="docs/priority.png" width="880" alt="Timbre's microphone priority: Switch automatically on, USB Microphone first (in use), MacBook Pro Microphone second, AirPods Pro third, each with up and down arrows, and a Mute every microphone switch with the shortcut Control-Option-M"></p>

Rank your outputs and your microphones, first choice to last. With **Switch automatically** on, whenever a
device connects or leaves Timbre switches to the highest one that's there. So your AirPods can connect and
play while your desk microphone keeps doing the talking: put the microphone above the AirPods. Or put the
AirPods first and they take over the moment they connect.

- Pick another one yourself any time: it stays until something connects or disconnects.
- New devices join at the bottom. Devices that aren't connected stay in the list until you remove them.
- A small note under the menu bar says when Timbre switches (turn it off in **Advanced Settings › Panel**).
- When an app uses your AirPods' own mic, macOS drops their sound to call quality. Timbre says so and
  offers a better microphone in one click.

**Mute every microphone.** One switch, or a shortcut from any app (⌃⌥M, ⌃⌥⌘M or ⌃⇧M), mutes every
microphone at once, so no app can hear you. Pick **Hold to talk** instead and they stay muted except while
you hold the shortcut, like a walkie-talkie. The menu bar icon turns into a crossed-out microphone while
they're muted, and a microphone that connects meanwhile is muted too. Quitting Timbre gives them back.
Some microphones (an iPhone used as a microphone, for one) have neither a mute switch nor a volume, and
Timbre tells you which.

### 👆 Point, pick, hold, drag

<p align="center"><img src="docs/controls.png" width="880" alt="Timbre's Sound buttons with the Spatial Audio button opened into a pod of two: Fixed, and Head Tracked selected"></p>

- **Spatial Audio** is one round button. While it's on, point at it and it opens into a pod of two,
  **Fixed** and **Head Tracked**. Click one, move away, and it closes again, showing your choice.
- **Boost**: click to turn it on or off. Press and hold, then drag up or right for more and down or left for
  less, from +1 to +12 dB. The trackpad clicks at every step, with a different click at 0 and +12.

### 🧰 Sound Pro

<p align="center"><img src="docs/pro.png" width="880" alt="Timbre's Sound Pro page for MacBook Pro Speakers: sample rate 44.1, 48 (selected) or 96 kHz, format 16-bit or 24-bit (selected), left and right channel volumes, a Swap left and right switch, and the output latency and buffer size"></p>

**Sound Pro**, above Sound Settings on the home page, has what Audio MIDI Setup has, for every output and
microphone, without the hunt:

| | |
|---|---|
| **Sample rate** | every rate the device offers |
| **Format** | bit depth, integer or floating point |
| **Source and clock** | built-in microphone or line in, internal or external clock, where the device has a choice |
| **Channels** | each channel's own volume |
| **Stereo** | swap left and right, or pick which two channels of an interface play stereo |
| **Alerts** | which output plays alerts and sound effects |
| **Timing** | latency, buffer size and the rate the device is really running at |

**Combine microphones.** Tick two or more and Timbre makes one input that has them all, kept in time with
each other. Recording apps (GarageBand, Logic, OBS, Audacity) see each microphone on its own channels, to
record a guest and you on separate tracks. Timbre removes only combined devices it made.

**Each output keeps its own sound.** Turn on **Remember for each output** on the Sound page and your
headphones, speakers and TV each keep their own equalizer, Spatial Audio and effects, switched as you
switch output.

### 🎧 AirPods and Beats

<p align="center"><img src="docs/airpods.png" width="880" alt="Timbre's AirPods Pro page: the model, AirPods Pro 2 (USB-C), each bud's and the case's battery, and the Noise Control choices Off, Transparency, Adaptive (ticked) and Noise Cancellation"></p>

When AirPods or Beats are connected, Timbre shows each bud's battery and the case's, and switches between
**Noise Cancellation, Adaptive, Transparency and Off**. It only offers the modes your pair actually has:
AirPods without noise cancellation just show their battery.

### 🌐 Spatial Audio for any headphones <sup>beta</sup>

<p align="center"><img src="docs/spatial.png" width="880" alt="Timbre's Spatial Audio page with Off, Fixed and Head Tracked (ticked), and the rooms Studio, Room, Living Room (selected) and Hall"></p>

Stereo played through headphones sounds like it's inside your head. Timbre renders it with **Apple's own
spatial audio engine** (the audio unit behind spatial audio on AirPods, built into macOS), so it sounds
like a pair of speakers in front of you instead. It works with any wired or Bluetooth headphones.

- **Fixed:** the speakers sit in front of you.
- **Head Tracked:** with AirPods or Beats that have head tracking, the speakers stay put when you turn
  your head.
- **Rooms:** Studio (just the speakers), Room, Living Room or Hall, from Apple's room reverb.
- **On a Mac's own speakers** it widens the sound past the edges of the screen.

It's a beta: tell us how it sounds. If **Spatialize Stereo** is on in Control Center's sound menu, turn it
off so the two don't stack.

### 🎚️ Ten-band equalizer

<p align="center"><img src="docs/equalizer.png" width="880" alt="Timbre's equalizer: a smooth curve above ten band sliders from 32 Hz to 16 kHz, and fifteen presets from Flat to Late Night"></p>

Ten bands from 32 Hz to 16 kHz and fifteen presets: Flat, Bass Boost, Bass Reducer, Treble Boost, Vocal,
Podcast, Loudness, Acoustic, Electronic, Hip-Hop, Jazz, Classical, Rock, Pop and Late Night. The curve is
drawn from the same filters that run on your sound, and Timbre leaves headroom so boosts don't distort.
Double-click a band to set it back to 0.

### ✨ Made for your ears

<p align="center"><img src="docs/effects.png" width="880" alt="Timbre's Sound page: Bass Boost at +4 dB, Volume Boost, Balance, and switches for Vocal Clarity and Night Mode (on), Crossfeed and Mono Audio"></p>

| Effect | What it does |
|---|---|
| **Bass Boost** | Up to +12 dB of low end |
| **Volume Boost** | Up to +12 dB louder, with a limiter so it never clips |
| **Balance** | Left to right |
| **Vocal Clarity** | Clearer voices for calls, podcasts and films |
| **Night Mode** | Quiet parts up, loud parts down, for listening at a low volume |
| **Crossfeed** | A little of each side into the other, like speakers in a room. Easier on headphones |
| **Mono Audio** | Both sides play the same sound, for one earbud or one ear |

**With everything off, Timbre doesn't touch your sound at all:** nothing runs, and sound goes straight from
your apps to your output. With an effect on, Timbre adds about 11 ms of delay, well below what you'd notice
in a video.

### ⌨️ Volume for every speaker

<p align="center"><img src="docs/keys.png" width="880" alt="A volume bar in macOS's style above Timbre's Advanced Settings: Volume Keys set to Automatic, 16 steps from silent to full, and the bar's position at bottom centre"></p>

macOS can't change the volume of a monitor's or TV's speakers over HDMI or DisplayPort. Timbre can: it gives
them a working volume slider, and the volume keys work again, with a bar in macOS's style. On outputs macOS
can set itself, the keys stay with macOS. When you play to several outputs at once, the keys turn them all
up and down together. Hold **⌥⇧** for quarter steps.

### 🕰️ Every Mac since 1984

<p align="center"><img src="docs/looks.png" width="880" alt="Seven Timbre panels side by side, each showing the same AirPods volume, Noise Control and Sound buttons and output list in a different look: Macintosh (1984) in black and white, Platinum (Mac OS 8 and 9) in grey with bevels, Aqua (10.0 to 10.4) with pinstripes and blue gel buttons, Leopard (10.5 to 10.9), Yosemite (10.10 to 10.15), Big Sur (macOS 11 to 15) and Liquid Glass (macOS 26 on)"></p>

Timbre can look like the Mac you grew up with. **Options › Advanced Settings › Look** has two choices:

- **Panel**: Timbre's menu as the first Macintosh (1984), Mac OS 8 and 9 (Platinum), Mac OS X 10.0 to 10.4
  (Aqua), 10.5 to 10.9 (Leopard), OS X 10.10 to macOS 10.15 (Yosemite), macOS 11 to 15 (Big Sur) or macOS 26
  and later (Liquid Glass). Every control is redrawn for its years: sliders, the equalizer's bands and curve,
  round buttons, switches, check boxes, preset buttons, choice rows, the highlight under the pointer,
  dividers, fonts, corners and shadows.
- **Volume bar**: the bar the volume keys show, as Aqua's dark square (Mac OS X up to 10.9), the frosted
  square of OS X 10.10 to macOS 15, the pop-up of macOS 26 to 27.1 (Tahoe, titled with the output you're
  playing to) or the bar of macOS 27.2 and later. Picking one shows it on screen for a moment.
- **Keep them matched** (on at first) moves the other look to the same years when you pick one. Turn it off
  to mix them: a Platinum panel with the macOS 27 bar, say.
- Both start on **Automatic**, which follows your macOS, so nothing changes until you pick a look. On macOS 26
  and later that's Liquid Glass; on macOS 14 and 15, the Big Sur panel and the frosted square.

<p align="center"><img src="docs/bars.png" width="880" alt="Six volume bars, each about two-thirds full: Aqua's dark see-through square with a white speaker and a row of blocks, Yosemite's frosted square with a speaker, a black-and-white Macintosh bar with a double frame, a grey Platinum bar with lavender segments, Tahoe's pop-up titled AirPods Pro with a slider, and macOS 27's capsule with a speaker and segments"></p>

**What's drawn from the real thing and what's new.** Each bar has the size and layout of the bar its macOS
showed (the same as that macOS's brightness bar), and the speaker in it shows no waves when silent and one,
two or three as you turn it up. The first Macintosh and Mac OS 8 and 9 had no volume bar on screen, so
Timbre's bars for them are new, drawn in the style of their day. Everything is drawn by Timbre, the speakers
included: no Apple artwork or fonts are included. The classic panels use fonts that come with every Mac
(Silom in place of Chicago, Krungthep in place of Charcoal, plus Geneva and Lucida Grande), so they're close
to the originals rather than pixel copies. The classic looks are light only, as those systems were; Yosemite,
Big Sur and Liquid Glass follow Dark Mode.

### 🔄 Updates

<p align="center"><img src="docs/updates.png" width="880" alt="An Update available box at the top of the Timbre panel: Timbre 2.1.0, you have 2.0.0, What's new, with Ignore and Install buttons"></p>

- When a new version comes out, a small **Update available** box appears at the top of the panel. Click
  **Install** and Timbre downloads it, checks it, swaps it in and restarts in a second or two, or click
  **Ignore** to hide the box until the next version. (The picture shows an example: 2.1 isn't out yet.)
- Turn on **Install updates automatically** and Timbre installs new versions by itself, once the panel is
  closed and you've been away from the Mac for two minutes. It's off unless you turn it on.
- **Options › Updates** lists every version with what changed in it, and installs any of them, newer or older.
  You can also turn the box off, or turn off update checks altogether.

**Nothing is installed unless it passes Timbre's own check.** Every release is signed with Timbre's release
key (Ed25519), and Timbre refuses a download whose signature doesn't match the key built into it. Then the
app inside must be Timbre, be the version the release says it is, and have an intact code signature. A
download that fails any of these is deleted and nothing changes. Timbre waits until it has quit before it
moves the old copy aside and the new one in, and puts the old one back if that fails.

### ⚙️ Make it yours

**Options › Advanced Settings** has:

| Setting | Choices |
|---|---|
| Volume keys | Automatic (default: only for outputs macOS can't set, and for several outputs at once), always, or off |
| Presses from silent to full | 8, 16 (default) or 32 |
| Volume bar | on or off; any of nine spots on the screen (default bottom centre) |
| Panel look | Automatic (your macOS), Macintosh, Platinum, Aqua, Leopard, Yosemite, Big Sur or Liquid Glass |
| Volume bar look | Automatic (your macOS), Macintosh, Platinum, Aqua, Yosemite, Tahoe or macOS 27 |
| Keep the two looks matched | on (default) or off |
| Menu bar icon | six symbols; a small dot shows while effects are on |
| Volume next to the menu bar icon | on or off |
| Keyboard shortcut to open Timbre | off, ⌃⌥S, ⌃⌥⌘S or ⌃⌥A (no permission needed) |
| Shortcut to mute every microphone | off, ⌃⌥M, ⌃⌥⌘M or ⌃⇧M; press to mute, or hold to talk |
| What the panel shows | Sound buttons, apps, AirPods and Beats, microphone, device icons, percentages |
| Notice when Timbre switches | on (default) or off |
| Where the panel opens | the screen you clicked, or the main display |

To open the panel from Shortcuts or a script, run `~/Applications/Timbre.app/Contents/MacOS/Timbre --post-toggle`.

## Beyond Control Center

| | Control Center | Timbre |
|---|:---:|:---:|
| Switch output | ✓ | ✓ |
| Switch microphone and set its level | System Settings | ✓ |
| A volume for each app, and muting one app | — | ✓ |
| Outputs and microphones ranked, switched automatically | — | ✓ |
| Keep your own mic when AirPods connect | — | ✓ |
| Mute every microphone with a shortcut, or hold to talk | — | ✓ |
| Play to several outputs at once, each with its own volume | Audio MIDI Setup | ✓ one click |
| Combine microphones into one input | Audio MIDI Setup | ✓ one click |
| Bit depth, channel volumes, swap left and right, clock, alert output | Audio MIDI Setup | ✓ |
| Each output keeps its own equalizer and effects | — | ✓ |
| Volume for HDMI and DisplayPort speakers, with the volume keys | — | ✓ |
| AirPods battery for each bud and the case | Bluetooth menu | ✓ |
| AirPods noise control | ✓ | ✓ |
| Spatial Audio for stereo | AirPods and Beats | ✓ any headphones (beta) |
| 10-band equalizer with presets | — | ✓ |
| Bass Boost, Volume Boost, Vocal Clarity, Night Mode, Crossfeed | — | ✓ |
| Mono Audio and Balance | System Settings | ✓ |
| Sample rate | Audio MIDI Setup | ✓ |
| Keyboard shortcut, menu bar icon and panel layout | — | ✓ |

## Download

Get **Timbre.dmg** from [Releases](../../releases/latest), open it and drag Timbre to Applications.

Timbre is signed locally ("ad hoc"), not notarised by Apple, so the first launch needs one extra step
(updates Timbre installs itself don't need it again):

1. Open Timbre. macOS says it can't check it for malicious software. Click **Done**.
2. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to Timbre.
3. Confirm with your password or Touch ID.

If you'd rather trust only code you've read, build it yourself instead. It takes about a minute.

## Build it yourself, fully offline

All of Timbre is in this repository: about 10,200 lines of Swift in [`Sources/`](Sources) and one
[`build.sh`](build.sh). There's no Xcode project, no package manager, no dependencies and no binary
assets: even the app icon is drawn in code ([`DevTools.swift`](Sources/DevTools.swift)). The build
downloads nothing. It runs only Apple's own `swiftc`, `iconutil`, `codesign` and `hdiutil`.

You need an Apple silicon Mac with macOS 14.2 or later and Apple's Command Line Tools (a one-time download
from Apple; after that, building needs no internet):

```bash
xcode-select --install
```

Get the source (green **Code** button › *Download ZIP*, or `git clone`), then in the `Timbre` folder:

```bash
./build.sh
```

```bash
./build.sh --install
```

```bash
./build.sh --dmg
```

To prove the build doesn't touch the network, run it with macOS's sandbox blocking every connection.
It builds exactly the same:

```bash
sandbox-exec -p '(version 1)(allow default)(deny network*)' ./build.sh --install
```

`./build.sh` builds `build/Timbre.app`. `--install` copies it to `~/Applications` and opens it.
`--dmg` makes `build/Timbre.dmg`. A copy you build yourself isn't quarantined, so it opens without the
Gatekeeper step. (`--release` also signs the DMG for a GitHub release. That needs the release key, which
only the maintainer has.)

A copy you build yourself checks for updates too, and would install the official release if you clicked
Install. To keep running only code you've built, turn off **Check for updates** in Options › Updates.

Check for yourself that the update check is Timbre's only network code. This search finds one
`URLSession`, in [`Updater.swift`](Sources/Updater.swift), and nothing else:

```bash
grep -rnE "URLSession|NWConnection|CFSocket|CFStream|NSURLConnection|socket\(" Sources
```

## Permissions

| Permission | Used for | Asked when |
|---|---|---|
| **System audio** (macOS lists it under Screen & System Audio Recording) | Processing what's playing, for app volumes, the equalizer, Spatial Audio, effects and the volume of HDMI and DisplayPort speakers. In memory only: nothing is recorded | The first time you turn an app down, turn on an effect, or choose an output macOS can't set the volume of |
| **Bluetooth** | Reading your AirPods' or Beats' battery and switching their noise control | The first time you play to Bluetooth headphones |
| **Accessibility** | Taking the volume keys from macOS, for outputs macOS can't set. Special keys only, never what you type | When you turn the volume keys on, or click **Allow** in **Advanced Settings › Volume Keys** |
| **Motion** | Head tracking for Spatial Audio, if macOS asks | The first time you choose **Head Tracked** |

No microphone, no Screen Recording, no Input Monitoring, no Full Disk Access, no Location, no password.
The only network use is the update check, which you can turn off ([Privacy](#privacy)).

## How it works

| Feature | How | Tested |
|---|---|---|
| Outputs, microphones, volume, mute, sample rate | Core Audio (public API) | ✅ volume set, read back and restored on a Mac's speakers; everything put back as it was |
| Several outputs at once | A Core Audio multi-output device (the same kind Audio MIDI Setup makes), with drift correction so every output stays in time | ⚠️ not yet tried on real hardware: the test Mac had only one output |
| Effects and Spatial Audio | A Core Audio process tap (macOS 14.2+) takes what your apps play, Timbre processes it in real time and plays it to the output through a private device only Timbre can see. Nothing is allocated or locked on the audio thread | ✅ live on a Mac's speakers: a quiet test tone went through the tap and the effects and came out, adding 10.7 ms (11.3 ms with Spatial Audio); the private devices are gone once it stops, and a force-quit mid-run leaves nothing behind |
| Equalizer and effects | Biquad filters (RBJ), a compressor for Night Mode, a crossfeed filter and a −0.3 dBFS limiter, in Swift | ✅ 16 checks: each band's gain, a flat EQ passes sound unchanged, the limiter holds, Night Mode, Bass Boost, Volume Boost, Balance, Mono, Crossfeed |
| Spatial Audio | Apple's AUSpatialMixer with its own HRTF (your personalised one, if you've set it up on iPhone) and head tracking, plus Apple's room reverb | ✅ the sound reaches each ear at a different time and level, as from a speaker in front of you; each room adds the reverb tail it should. ⚠️ head tracking not yet tried with AirPods |
| AirPods and Beats | macOS's Bluetooth framework (private calls) for battery and noise control; Core Motion to check for head tracking | ⚠️ not yet tried with AirPods connected |
| Volume keys | A Quartz event tap for special keys only, and only while the keys are for an output macOS can't set; the bar is Timbre's own window, in the look you chose | ✅ which presses Timbre takes, step sizes and ⌥⇧ quarter steps. ⚠️ not yet tried on HDMI speakers |
| Looks | Each control draws itself for the chosen look; the panel's and the volume bar's window shape, material and shadow change with it. Fonts that come with macOS; no Apple artwork | ✅ the look rules (defaults, keeping them matched, a look from a newer version) self-tested; every look drawn from the real views, compared side by side and reviewed on macOS 27; a real panel window dressed in every look on screen, there and back, and each bar look's window shown live at its size. ⚠️ Automatic on macOS 14 and 15 (the Big Sur panel and the frosted square) hasn't been run on those versions |
| App volumes | A process tap for each app you've turned down (and one for everything else), mixed at each app's volume through the same private device as the effects. Changing a volume doesn't restart anything | ✅ live: a quiet test tone from `afplay` got a tap of its own; muted, it left the mix (0.0160 on its tap, 0.0000 into the mix); at 50% it was 20 dB quieter, as macOS's volume curve; no restart, nothing left behind |
| Priority | Core Audio's device list; Timbre acts only when devices come or go, never on its own | ✅ live with two microphones: automatic switching, a manual pick that stands, and new devices at the bottom; your microphone and settings put back. ⚠️ AirPods connecting not yet tried |
| Sound Pro | Core Audio's public stream and device properties, the same ones Audio MIDI Setup changes; combined microphones are Core Audio aggregate devices | ✅ every setting read on 5 devices; left and right swapped and back on a Mac's speakers; a combined microphone made from two (3 channels, clocked by the wired one) and removed |
| Each output's own sound | Timbre saves the sound settings under each output's ID and loads them when that output becomes the one playing | ✅ switching between two made-up outputs loads each one's own sound, and a new output starts from the current one. ⚠️ not yet tried by plugging in real headphones |
| Mute every microphone | Each microphone's mute switch, or its volume turned to zero and put back; the shortcut is a Carbon hot key, which needs no permission | ✅ live: 2 of 3 microphones muted and every mute and volume put back exactly. ⚠️ an iPhone used as a microphone has neither, so it can't be muted |
| Updates | GitHub's list of this repository's releases; an Ed25519 signature checked with CryptoKit; `hdiutil` opens the disk image read-only, macOS's own code-signature check runs on the app inside, and a short shell script swaps it in once Timbre has quit | ✅ 23 checks, including a real install into a temporary folder; a changed byte, another key's signature and an app that isn't the version its release claims are all refused with nothing changed |

AirPods battery and noise control use private calls, so Timbre can't be on the Mac App Store. If a macOS
update removes one, that control shows as unavailable instead of crashing; everything else keeps working.

**Self-tests.** Run these from `~/Applications/Timbre.app/Contents/MacOS/Timbre`:

- `--selftest` prints every output and microphone Timbre can see, with its details.
- `--selftest-sound` runs 42 checks of the equalizer, effects, Spatial Audio, settings and looks, on test
  signals and made-up settings only (your own settings aren't read or changed).
- `--selftest-live` (run with `open`) sets the volume, reads it back and puts everything back as it was.
- `--selftest-engine` (run with `open`) plays a quiet test tone through the effects and Spatial Audio on
  your current output, then stops.
- `--selftest-updates [path/to/Timbre.dmg]` checks version numbers, the release list, the signature checks
  and the update box, then installs into a temporary folder (never over your copy). Given a DMG, it also
  checks that the DMG is signed with Timbre's release key.
- `--selftest-apps` (run with `open`) plays a quiet test tone with `afplay` and checks its own volume and
  mute, then stops.
- `--selftest-priority` switches between two of your microphones by priority, then puts your microphone and
  your priority settings back.
- `--selftest-pro` reads every device's settings, swaps left and right and back, and makes and removes a
  combined microphone.
- `--selftest-mics` mutes every microphone and unmutes them, checking each comes back exactly as it was.
- `--list-apps` lists the apps Core Audio sees, as Timbre groups them.
- `--selftest-bars` shows the volume bar in each look for half a second and checks its window.
- `--selftest-panel-looks` shows a panel with made-up data and dresses it in every look in turn, there and
  back, checking its corners, shadow and layout each time.
- `--render-looks <folder>` draws every panel look and bar look from the real views with made-up data, for
  comparing them side by side.

## Privacy

- **Your sound stays on your Mac.** Timbre processes it in memory as it plays. It never records it, never
  writes it to disk and never sends it anywhere. The tap and the device it plays through are private to
  Timbre: other apps can't see them.
- **The update check is the only connection Timbre makes.** A few seconds after it opens, then every six
  hours, it asks GitHub for this repository's list of releases (`api.github.com`), and it downloads a release
  from GitHub only when you install one (or automatic updates are on). It sends nothing about you or your
  Mac: no analytics, no accounts, no identifiers, no cookies. The only thing it sends is the user agent
  `Timbre/<version>`. GitHub sees your IP address, as any website does.
- **Turn off Check for updates** (Options › Updates) and Timbre never connects to anything.
- Settings stay in Timbre's own preferences on your Mac (`defaults read com.ranbirdhall.timbre`).
- **Timbre never listens to your microphone.** Ranking, muting and combining microphones change which one apps
  use, its mute switch and its volume; none of it needs the microphone permission.
- Timbre never sees what you type. macOS hands it only special keys (volume, brightness, media), and it acts
  on a volume key only while the keys are for Timbre; everything else goes straight on.

## Not in Timbre yet, and why

- **Song recognition.** Apple's ShazamKit only works in apps with a paid Apple developer account, and the
  open-source alternatives match songs against an online database, which would mean sending what you hear
  somewhere. Timbre won't do that, so this waits until it can be done privately.
- **Noise cancellation with your headphones' microphone.** Real noise cancellation plays the opposite of the
  noise into your ear within a fraction of a millisecond, from microphones on the outside of each ear cup.
  A headset's microphone is on the stem, pointed at your mouth, and over Bluetooth its sound reaches the Mac
  100 to 200 ms late. Anything played back that late adds noise instead of cancelling it, so no app can do
  this. AirPods' own noise cancellation runs on the chip inside them, and Timbre switches it.
- **Mixing several microphones into one voice for calls.** Combine Microphones gives recording apps every
  microphone on its own channels, but call apps like Zoom and FaceTime use only the first. Mixing them into
  one needs a virtual microphone (next point).
- **Voice effects for your microphone.** For other apps to hear a changed voice, macOS needs a virtual
  microphone: an audio driver installed with your password. That's a bigger step for your Mac's security,
  so it needs care and comes later.
- **Noise control for Sony, Bose and other headphones.** Each brand switches noise cancellation with its
  own private Bluetooth commands. Timbre's noise control is for AirPods and Beats.

## FAQ

**Intel Macs?** No, Timbre is Apple silicon only.

**Why does macOS ask to let Timbre use system audio?** That's the permission every app needs to process
what other apps play. Timbre uses it only while an effect, Spatial Audio or software volume is on, and only
on your Mac.

**Does Timbre change my sound when I'm not using it?** No. With every effect off, nothing runs and your
apps play straight to your output, exactly as without Timbre.

**Is it safe to let Timbre update itself?** It installs only what's signed with Timbre's release key, so a
file swapped on GitHub or along the way is refused. The key's private half stays on the maintainer's Mac
and isn't in this repository. If you'd rather decide yourself, leave automatic updates off and click
Install when you want to.

**Will a macOS update break it?** Possibly, for AirPods battery and noise control, which use private calls.
Those controls then show as unavailable; everything else keeps working.

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE): free to use, study, change and share for any non-commercial
purpose. Made by Ranbir Dhall.

<sub>Screenshots show demo data. Timbre isn't affiliated with or endorsed by Apple. Mac, MacBook Pro, AirPods,
Beats and Spatial Audio are trademarks of Apple Inc.</sub>
