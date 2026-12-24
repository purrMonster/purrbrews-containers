# luwak's sentences for Home Assistant

What makes "brief me" and "clean the kitchen" work by voice, or typed into Assist. Lights, timers and the time are Home
Assistant's own sentences and need nothing from here. No cloud and no language model is involved.

| File | Installed as | What it is |
|---|---|---|
| `custom_sentences/en/luwak.yaml` | `/config/custom_sentences/en/luwak.yaml` | What you can say |
| `packages/luwak.yaml` | `/config/packages/luwak.yaml` | What happens then: ask luwak for its spoken briefing, or start `script.tingu_clean_room` |

The spoken briefing gives counts only, never the title of a task or an email, because a room can have guests in it.

## Before you install

1. luwak runs on grinder with a `LUWAK_SPEAK_KEY`, and grinder's firewall lets cellar reach port 8791
   (`stacks/ai/luwak`, then `sudo ./firewall.sh` on grinder).
2. From cellar, `curl -s http://192.168.1.14:8791/healthz` answers `"ok":true`.
3. `script.tingu_clean_room` exists in Home Assistant and has a field called `area`.

## Install

On cellar, as `barista`:

```bash
bash /opt/purrbrews/stacks/home/homeassistant/luwak-voice/install.sh
```

It asks for luwak's speaking key and says where to find it. Home Assistant checks its configuration before the restart; if
the new files break something, the script puts everything back and stops. Run it again after a change in this folder.
`--remove` takes the sentences out again.

## Is it working?

Open Assist in Home Assistant (the chat bubble) and type:

- `brief me`: today's counts. "I couldn't get the briefing from luwak" means the key, the firewall or luwak itself; Home
  Assistant's log says which.
- `clean the kitchen`: Tingu really goes. "Tingu is still busy with the last room" means the script is still running.

## What you can say

- "Brief me", "read the briefing", "what's my briefing", "what matters today"
- "Clean the kitchen", "vacuum the PC room", "tell Tingu to clean the living room" (every room in the sentence file)
- "Start the vacuum", "clean the house", "dock the vacuum", "send the vacuum home", "stop the vacuum"

## Things worth knowing

- **Say "the vacuum" rather than "Tingu" in short commands.** In the test Whisper heard "Start Tingu" as "Dartingoo".
  "Tell Tingu to clean the PC room" was fine.
- **Don't give Whisper these commands as a hint** (`--initial-prompt`). It then hears "Tingu" perfectly, but it also hears
  "Turn off the bedroom light" in plain silence and in noise.
- **Home Assistant says "Turned off the lights" even when the bulb can't be reached.** Check the bulb if a light ignores you.
- **"The lights" means every exposed light in the room**, a camera's floodlight included.
- A room that isn't in the sentence file falls through to Home Assistant's own room cleaning, which Tingu rejects.
