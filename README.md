# Story Signals

Shows who found story logs in Subnautica 2 co-op.

When a teammate finds a story log, their name and suit color appear on the notification. The distance appears when available. Open the entry in your PDA to see who found it. Your own notifications keep their usual look.

**Test build 0.2.3** · Steam EA build 142521 · UE4SS 4.0.0

The host can now match a discovery to a player's unlock request and share the result with guests. Host attribution worked in co-op testing. Guest delivery still needs confirmation in a live session.

## Install

1. Close the game and install [UE4SS for Subnautica 2](https://www.nexusmods.com/subnautica2/mods/36?tab=files).
2. [Download the source ZIP](https://github.com/CaitlynJiang/SN2-StorySignals/archive/refs/heads/main.zip) and extract it.
3. Copy the inner `StorySignals` folder into `Subnautica2\Binaries\Win64\ue4ss\Mods` under the game install folder.

Check that `Mods\StorySignals\Scripts\StorySignalsRelay.lua` exists. Use the same version on the host and all guests. Start the game and play as usual. No console commands are required.

Use a private group for testing. The host sends an entry hash and a session player ID through the game's message system. Players without the mod may see the raw message. Each viewer looks up the name, color and distance locally.

## Try it

Open the UE4SS console with **~** or **F10**. Use a test save for new unlocks.

| Command | What it does |
| --- | --- |
| `ss_status` | Check the version and last notification. |
| `ss_ping` | Send a numbered test message from the host. |
| `ss_net` | Check the last ping and message counts. |
| `ss_players` | List player names, colors and distances. |
| `ss_trace` | Check how the last finder was identified. |
| `ss_pda test` | Preview a sample name on existing story entries. |
| `ss_pda live` | Return to real PDA credits. |
| `ss_pda` | Check the PDA mode and history status. |
| `ss_test` | Preview the next databank notification. Use `ss_test 128` to include a sample distance in meters. |
| `ss_distance off` | Hide distance for this session. It is on by default. Use `ss_distance on` to restore it. |
| `ss_cancel` | Cancel both previews. |

For a co-op test, cancel any previews. Run `ss_ping` on the host and compare the number with `ss_net` on the guest. Have the host pick up a new audio log. Check the guest's notification and PDA, then swap roles with another log.

## Discovery history

Story Signals only credits discoveries it observes. Guests keep credits for the current session. Credits inferred from pickup events, unlock requests or host messages also last only for that session, even on the host.

When a notification directly identifies the finder on a verified host or solo save, the mod can store display names in plain text, colors, entry paths and hashed identifiers in `StorySignals/Scripts/StorySignals.local.tsv`. Keep this file private. The mod leaves game saves untouched.

To disable disk history, set `rememberBylines = false` in [StorySignalsConfig.lua](StorySignals/Scripts/StorySignalsConfig.lua) and restart the game. To clear saved credits, close the game and delete only the local TSV file.

## TODO

- [ ] Send discovery messages only to guests running Story Signals.

## To test

- [ ] Swap pickup roles and verify the guest's notification and PDA credit.
- [ ] Check distances between two guests in a three-player session.
- [ ] Check what a guest without the mod sees when a teammate finds a log.

## Run the tests

From the repository root, run `lua Tests/mock.lua` with Lua 5.4 or 5.5 for HUD, PDA and save tests. With Python and [lupa](https://pypi.org/project/lupa/) installed, run `python Tests/peers.py` to simulate host and guest messages. Both suites run offline.
