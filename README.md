# Story Signals

Shows who found story logs in Subnautica 2 co-op.

When a teammate finds a story log, their name and suit color appear on the notification. Open the entry in your PDA to see who found it. Your own notifications keep their usual look.

**Test build 0.2.1** · Steam EA build 142521 · UE4SS 4.0.0

The mod only shows a name when the game identifies the finder. Multiplayer attribution is still being tested.

## Install

1. Close the game and install [UE4SS for Subnautica 2](https://www.nexusmods.com/subnautica2/mods/36?tab=files).
2. [Download the source ZIP](https://github.com/CaitlynJiang/SN2-StorySignals/archive/refs/heads/main.zip) and extract it.
3. Copy the inner `StorySignals` folder into `Subnautica2\Binaries\Win64\ue4ss\Mods` under the game install folder.

Check that `Mods\StorySignals\Scripts\main.lua` exists. Start the game and play as usual. Each player who wants the visuals needs the mod. No console commands are required.

## Try it

Open the UE4SS console with **~** or **F10**. Use a test save for new unlocks.

| Command | What it does |
| --- | --- |
| `ss_status` | Check the version and last notification. |
| `ss_pda test` | Preview a sample name on existing story entries. |
| `ss_pda live` | Return to real PDA credits. |
| `ss_pda` | Check the PDA mode and history status. |
| `ss_test` | Preview the next databank notification. Use `ss_test 128` to include a sample distance in meters. |
| `ss_distance on` | Show teammate distance for this session. Use `ss_distance off` to hide it or `ss_distance` to check the setting. |
| `ss_cancel` | Cancel both previews. |

For a co-op test, cancel any previews and have a teammate pick up a new audio log. Check the name and color on the notification and in the PDA. Then swap roles.

## Discovery history

Story Signals can only credit discoveries it observes. It cannot fill in old entries. Guests keep credits for the current session.

On a verified host or solo save, the mod stores display names in plain text, colors, entry paths and hashed identifiers in `StorySignals/Scripts/StorySignals.local.tsv`. Keep this file private. The mod leaves game saves untouched.

To disable disk history, set `rememberBylines = false` in [StorySignalsConfig.lua](StorySignals/Scripts/StorySignalsConfig.lua) and restart the game. To clear saved credits, close the game and delete only the local TSV file.

## Run the tests

From the repository root, run `lua Tests/mock.lua` with Lua 5.4. The tests simulate HUD updates, PDA credits and save changes without launching the game.
