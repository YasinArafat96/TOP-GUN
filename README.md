# TOP GUN: Alien Invasion

A 2D space shooter written completely in **8086 assembly language**. It runs in VGA mode 13h (320 x 200, 256 colours) and fits in one 39 KB `.COM` file, with all graphics, music and levels inside.

**[Play it in your browser](https://yasinarafat96.github.io/TOP-GUN/)** (runs with [js-dos](https://js-dos.com), GPL-2.0)
**[Itch.io Link](https://yasheese.itch.io/top-gun)**

![Gameplay](docs/gameplay.gif)

## Features

- 3 levels with 5 enemy groups and a boss each, then a final boss with 4 health bars
- 9 enemy types, each with its own attack or defence trick
- 3 weapons, 3 special abilities, 3 kinds of orbs and 2 debuffs
- Combo system, 3 difficulty settings and a saved best score
- PC speaker music and sound effects
- Flicker-free animation and support for several keys held at once

## Screenshots

### Weapons and abilities

| V-laser | Bomb |
|:---:|:---:|
| ![V-laser](docs/02-v-laser.png) | ![Bomb](docs/03-bomb.png) |

| PERMAFROST: enemies are frozen | FLASHFLASH: star-shaped blink attack |
|:---:|:---:|
| ![PERMAFROST: enemies are frozen](docs/04-permafrost.png) | ![FLASHFLASH: star-shaped blink attack](docs/05-flashflash.png) |

| BLOODBANE: enemies are cursed | Title screen |
|:---:|:---:|
| ![BLOODBANE: enemies are cursed](docs/06-bloodbane.png) | ![Title screen](docs/01-title.png) |

### Bosses

| Level 1: Hive Queen | Level 2: Iron Mantis |
|:---:|:---:|
| ![Level 1: Hive Queen](docs/07-boss-1-hive-queen.png) | ![Level 2: Iron Mantis](docs/08-boss-2-iron-mantis.png) |

| Level 3: Void Eye | Final boss: The Overlord |
|:---:|:---:|
| ![Level 3: Void Eye](docs/09-boss-3-void-eye.png) | ![Final boss: The Overlord](docs/10-overlord-1-no-buff.png) |

| Overlord: stolen shield | Overlord: stolen regeneration |
|:---:|:---:|
| ![Overlord: stolen shield](docs/11-overlord-2-shield.png) | ![Overlord: stolen regeneration](docs/12-overlord-3-regeneration.png) |

| Overlord: stolen immunity | Victory screen |
|:---:|:---:|
| ![Overlord: stolen immunity](docs/13-overlord-4-immunity.png) | ![Victory screen](docs/17-victory.png) |

<details>
<summary>More screens</summary>

| How to play | Enemy intel |
|:---:|:---:|
| ![How to play](docs/14-how-to-play.png) | ![Enemy intel](docs/15-enemy-intel.png) |

| Game over |  |
|:---:|:---:|
| ![Game over](docs/16-game-over.png) |  |

</details>

## Play the game

You need Windows and [DOSBox](https://www.dosbox.com).

1. Install DOSBox in its default folder.
2. On this page, click **Code > Download ZIP** and unzip it.
3. Double-click `RUN_GAME.bat`.

If you use another system, or the `.bat` file cannot find DOSBox, open DOSBox and type this (change the path to your folder):

```
mount c C:\TOPGUN
c:
cycles 25000
TOPGUN.COM
```

## Controls

| Key | Action |
|---|---|
| Arrows or W A S D | Fly |
| Space (hold) | Basic gun |
| Z or J | V-laser (3 second cooldown) |
| X or K | Bomb (7 second cooldown) |
| 1, 2, 3 | Use an ability |
| P | Pause |
| M | Sound: all, effects only, off |
| Esc | Menu |

<details>
<summary>Demo keys (for testing; the score is not saved after using them)</summary>

| Key | Action |
|---|---|
| F1, F2, F3 | Go to level 1, 2, 3 |
| F4 | Go to the final boss |
| F5 | Get all three abilities |
| F6 | Drop the next orb |
| F7 | Finish the group or the boss health bar |
| F8 | Player cannot be hurt (on/off) |
| F9 | Get BLIND |
| F10 | Get SLOWPOKE |

</details>

## Game guide

![Bosses, enemies, orbs and the player's jet](docs/sprites.png)

### Enemies

| Enemy | Health | What it does |
|---|---|---|
| Wasp | 2 | Weaves and shoots straight down |
| Kamikaze | 2 | Dives at you and explodes; gets faster when hit |
| Jelly | 4 | Throws SLOWPOKE balls; teleports when hit |
| Raptor | 4 + 3 shield | Fires fast aimed plasma |
| Crab | 7 | Fires 3 shots; a closed shell blocks the gun and halves laser and bomb damage |
| Wraith | 5 | Turns invisible; throws BLIND balls |
| Reaver | 6 | Dodges shots, dives and bursts into splinters |
| Sentinel | 12 | Repairs itself; fires bursts of 4 |
| Warlock | 9 | Reflects every third gun shot; throws both debuffs |

### Bosses

| Level | Boss | Style |
|---|---|---|
| 1 | Hive Queen | Bullet fans, stingers and Kamikaze helpers |
| 2 | Iron Mantis | Claw shots and a heavy beam |
| 3 | Void Eye | Bullet spirals, debuffs and teleporting |
| Final | The Overlord | Steals the three buffs you won |

Each Overlord health bar is a new phase: no buff, then **shield**, then **regeneration** (it heals when you are hit), then **immunity** (only the basic gun works).

### Orbs

The last enemy of a group drops a random orb. In the final fight, a 5x combo gives one.

| Orb | Effect |
|---|---|
| Triangle | Cooldowns run twice as fast for 10 seconds |
| Circle | One health bar back (maximum 5) |
| Square | One random ability |

### Abilities

Each ability can be used once. Unused abilities are lost when the level ends.

| Key | Ability | Effect |
|---|---|---|
| 1 | PERMAFROST | Freezes all enemies and their bullets for 4 seconds |
| 2 | FLASHFLASH | The jet blinks between the points of a star and shoots |
| 3 | BLOODBANE | For 8 seconds, damage to one cursed enemy also hits all the others |
| 3 | BLOODTHIRST | Replaces BLOODBANE in the final fight: drains the boss for 8 seconds |

### Debuffs

- **BLIND:** your weapons miss for about 3 seconds.
- **SLOWPOKE:** your jet flies slowly for 4 seconds.

## Build from source

You need Windows and the free assembler [JWasm](https://github.com/Baron-von-Riedesel/JWasm/releases). It is not included in this repository.

1. Download the Windows version and put `jwasm.exe` in this folder.
2. Edit `TOPGUN.ASM` and save it.
3. Double-click `BUILD.bat`. It builds `TOPGUN.COM` and starts the game.

If there is a mistake, the window shows its line number and the old `TOPGUN.COM` is kept.

The source uses emu8086 (MASM style) syntax. It can also be opened in emu8086, but compiling there can take more than half an hour. Inside the emu8086 emulator the game switches to a light mode with fewer effects, because the emulator is slow.

## Files

| File | Purpose |
|---|---|
| `TOPGUN.ASM` | The full source code: game, graphics, music and levels |
| `TOPGUN.COM` | The game, ready to play |
| `RUN_GAME.bat` | Starts the game in DOSBox |
| `BUILD.bat` | Builds the game with JWasm, then starts it |
| `topgun.conf` | DOSBox settings |
| `docs/` | Pictures for this page |

The game creates `TOPGUN.HI` to store your best score.

## How it works

Every frame follows three steps:

1. **`begin_frame`** wipes the old objects from a hidden copy of the screen.
2. **`draw_all`** draws everything into that hidden copy and notes which areas changed.
3. **`end_frame`** waits for the vertical retrace, then copies only the changed areas to video memory.

This is called double buffering with dirty rectangles. It keeps the animation smooth and free of flicker.

### Memory

| Segment | Content (64 KB each) |
|---|---|
| CS | Code, data and stack |
| CS + 1000h | Back buffer (the hidden screen) |
| CS + 2000h | Background picture of the level |
| CS + 3000h | Unpacked sprites: normal, frozen and cursed |

### Main techniques

- **Pixels:** the byte at `A000:(y*320 + x)` is one pixel.
- **Smooth movement:** positions are stored in 1/16 pixel.
- **Keyboard:** the game has its own INT 09h handler, so several keys work together.
- **Sprites:** they are text art in the source. Only the left half is stored, and the code mirrors it.
- **Backgrounds:** the planet, nebula and stars are calculated, not stored as pictures.
- **Swinging and aiming:** a 64-step sine table is used.
- **Screen shake and flashes:** the code changes the VGA start address and the colour palette.
- **Sound:** the PC speaker is driven through timer channel 2.
- **Best score:** it is read and written with INT 21h file functions.

### Where to look in the code

Search for these names in `TOPGUN.ASM`:

| Feature | Names |
|---|---|
| Enemies | `enemy_ai`, `enemy_attack`, `enemy_defence`, `hit_enemy` |
| Weapons | `update_player`, `update_pbullets`, `update_laser`, `bomb_explode` |
| Orbs | `group_loss`, `orb_random`, `orb_take` |
| Levels | `update_level`, `wave_tab`, `spawn_wave` |
| Abilities | `use_ability`, `update_abilities`, `curse_chain` |
| Debuffs | `debuff_blind`, `debuff_slow` |
| Bosses | `boss_ai`, `next_phase`, `regen_boss`, `say_immune` |
| Drawing | `draw_sprite`, `rect_add`, `copy_rects` |
| Sound | `spk_set`, `snd_tick`, `music_step` |

## Team

University group project, Group 2, Section 7.

- Md. Yasin Arafat
- MD. Abdullah Al Jubair

## Credits

- [JWasm](https://github.com/Baron-von-Riedesel/JWasm) assembler
- [DOSBox](https://www.dosbox.com) emulator
