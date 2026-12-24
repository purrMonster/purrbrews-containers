# Voice

**Each ThinkCentre is a room's voice assistant.** sieve (living room), percolator
and cellar each have a USB speaker and a conference-room mic, and each runs its
own speech-to-text and text-to-speech. Home Assistant on cellar decides what to
do with what was said. Nothing leaves the house; no cloud voice service is
involved (owner, 2026-11-17). The code is `stacks/voice/` (W4, written
2026-11-18); bringing it up is phase 9 of the [migration plan](migration-plan.md).

## How a request flows

```
room mic ──► voice-satellite ──(ESPHome API, tcp/6053)──► Home Assistant (cellar)
             wake word here                                 │
                                                            ├─(Wyoming, tcp/10300)─► whisper   speech → text
                                                            ├─ intent: what to do (Assist)
                                                            └─(Wyoming, tcp/10200)─► piper     text → speech
room speaker ◄── voice-satellite ◄──────── the reply's audio ─┘
```

All three containers run on the room's own machine. Home Assistant's pipeline for
that room names that machine's Whisper and Piper, so each room's speech is
transcribed and its reply spoken by its own ThinkCentre.

| App | Image | Port, open to | Does |
|---|---|---|---|
| `whisper` | `rhasspy/wyoming-whisper` 3.8.1 | tcp/10300, cellar only | speech to text (faster-whisper, CPU) |
| `piper` | `rhasspy/wyoming-piper` 2.5.3 | tcp/10200, cellar only | text to speech |
| `voice-satellite` | `ghcr.io/ohf-voice/linux-voice-assistant` 1.1.18 | tcp/6053 and mDNS, cellar only | wake word, mic in, speaker out |

The Wyoming protocol and the ESPHome API have no authentication of their own, so
the firewall is the guard: each app's `firewall` file lets cellar (Home Assistant's
node, since 2026-11-22) in and nothing else. A test checks it on all three nodes.

## Decisions

- **The satellite is Linux Voice Assistant**, not Wyoming Satellite. Wyoming
  Satellite is no longer maintained; Linux Voice Assistant replaced it. It speaks
  the ESPHome protocol, so Home Assistant adds it as an ESPHome device and gets
  the newer features (timers, stop word, media player, continued conversation).
  The wake word is built in (microWakeWord; "okay nabu" until chosen otherwise
  in HA), so there's no separate openWakeWord service.
- **Audio goes through the host's PipeWire**, as the ops user, over its
  PulseAudio socket, which is how the image expects it. Headless Debian has
  none, so `stacks/voice/voice-satellite/host-setup.sh` sets it up once per
  machine. `prepare.sh` won't start the satellite without it.
- **Whisper model `base-int8` to start, everywhere** (`VOICE_WHISPER_MODEL`,
  `stacks/fleet.env`). The i3-7100T has two cores. `tiny-int8` is faster and
  less accurate; `small-int8` is likely too slow for these i3s. Nothing here is
  measured yet: the first room settles it (below). percolator also runs the
  household apps, so it's the first to drop to `tiny-int8` if replies lag; its
  `local.env.example` has the line.
- **Piper voice `en_US-lessac-medium`** (`VOICE_PIPER_VOICE`). Any voice from
  Piper's list works; it downloads on first start.
- **Images one release back:** Whisper 3.9.0 and Piper 2.5.4 came out on
  2026-11-17, the day before these were pinned.

## What the first room needs

**The PC Room first, on cellar** (owner, 2026-12-24; it was sieve's, the living room). cellar, percolator and grinder all stand
in the PC Room, so percolator needs no voice of its own unless it moves. A read-only check on 2026-12-23 found that
sieve had logged 8 unclean restarts from 12 to 19 December, cause unknown. sieve is the home's DNS, and the second resolver
on mochaPot wasn't answering, so nothing new goes on sieve until that is explained. cellar had 13.1 GB of memory available,
and voice needs cellar in any case, because Home Assistant is there.

- One **USB speakerphone** (speaker and mic in one, with echo cancellation), plugged into cellar. A separate USB speaker and
  USB mic also work, but then the satellite can hear its own voice (*Not covered yet*).
- In the PC Room (owner, 2026-12-24): an Audio Array AM-C28 USB microphone, with the speaker on its 3.5 mm jack. cellar sees one
  device that records and plays, and can't tell if a speaker is on the jack. The mic can hear the speaker, so keep them apart.
- Within normal speaking distance, not behind the TV.
- Internet for the first start only: Whisper and Piper download their models then.

Nothing else is plugged in anywhere: luwak (grinder) is reached over the LAN.

**What speech may use.** Whisper gets at most 2 of the i3's 4 CPU threads and 1.5 GB of memory, Piper 1 thread and 512 MB, the
satellite 1 thread and 256 MB. Whisper and Piper also give way when another container needs the CPU. Each of the three
containers has its limits in its compose file.

## Bringing up a room

On the node, in `/opt/purrbrews/nodes/<node>`, with the speaker and mic plugged in:

1. **Audio, once:**

   ```bash
   sudo /opt/purrbrews/stacks/voice/voice-satellite/host-setup.sh
   ```

   It installs PipeWire, keeps the ops user's session running from boot, and
   lists the speakers and mics it sees. If the defaults aren't the USB ones, run
   it again with `--sink <name> --source <name>`. Then, as barista:
   `pw-play /usr/share/sounds/alsa/Front_Center.wav` (the speaker), and
   `pw-record /tmp/t.wav` for five seconds, Ctrl-C, `pw-play /tmp/t.wav` (the mic).
2. **The apps:** `sudo ./firewall.sh`, then `./compose.sh whisper up -d`,
   `./compose.sh piper up -d`, `./compose.sh voice-satellite up -d`. Whisper and
   Piper download their model on the first start; `docker ps` shows them
   *healthy* once they listen.
3. **In Home Assistant** (Settings → Devices & services):
   - *Add integration* → **Wyoming Protocol** → the node's address, port 10300.
     Again with port 10200.
   - The satellite shows up under *Discovered* as an ESPHome device. If not,
     *Add integration* → **ESPHome** → the node's address, port 6053.
   - Settings → **Voice assistants** → *Add assistant*, named for the room:
     conversation agent Home Assistant, speech-to-text this node's
     faster-whisper, text-to-speech this node's Piper. Pick Piper yourself:
     Google Translate can be in the same list, and that one is a cloud service.
   - On the satellite's device page: *Assistant* set to that room's assistant
     (the default one has no speech-to-text), its wake word, and its **area**
     set to the room, so that "turn off the lights" means this room's.
   - Voice assistants → **Expose**: only what a voice may switch. Take out the
     camera's floodlight, or "turn on the lights" switches it on too.
4. **Prove it:** say the wake word, then "what time is it". The reply should come
   from that room's speaker. Voice assistants → the room's assistant → ⋮ →
   *Debug* shows each step's time; write the speech-to-text times in the runbook.
   If they're over about two seconds, try `tiny-int8` on that node
   (`VOICE_WHISPER_MODEL` in its `.env.local`, then `./compose.sh whisper up -d`).

5. **luwak's sentences** ("brief me", "clean the kitchen"), once for the house, on cellar:
   [`stacks/home/homeassistant/luwak-voice/`](../stacks/home/homeassistant/luwak-voice/README.md).

One room end to end first (the PC Room), then sieve's once its restarts are explained.

## What was tried without the hardware (2026-12-24)

In a sandbox: these Whisper and Piper images, Linux Voice Assistant 1.1.18 built from its source, Home Assistant 2026.11.2
with made-up devices, a virtual mic and speaker, and Piper's voice doing the talking. From "okay nabu" to the spoken reply,
lights, room cleaning, timers and "brief me" worked. With a clean signal, and within the limits
above, `base-int8` took about 1.1 s per command on a server CPU. The i3 will be slower, and a real room is noisier.

After a restart without internet, Whisper needed about 25 s before it answered: it tries to reach its download site first.

## Not covered yet

- **Echo cancellation.** A satellite that hears its own speaker can wake itself.
  A speakerphone with built-in echo cancellation avoids it; otherwise PipeWire's
  `echo-cancel` module can, set up once the hardware is known.
- **Monitoring.** Gatus doesn't check the voice ports yet. Each container has a
  healthcheck, so `docker ps` and Komodo show a stuck one.
- **Backups.** Nothing in these apps is worth backing up: models and voices
  download again, and the satellite's few preferences are set again in HA.
