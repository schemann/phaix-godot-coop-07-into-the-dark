# Into the Dark

Project files for tutorial 07 of the Godot Co-op series by Phaix on YouTube (https://www.youtube.com/@Phaix).

A dark facility for a co-op game in Godot 4: flashlights that every player sees, a battery that the host counts and the ship charges, and stamina for sprinting, predicted in the player's own game and corrected by the host. Up to six players.

## Steps

Every step of the video is its own folder in `steps/`, the exact state at the end of that
part. Open the project in Godot 4.8, then open `steps/<step>/main.tscn` and press F6 to run
that step. The project's main scene is the final step.

| Folder | Part of the video |
|---|---|
| `steps/step_00_start` | Starting point (the final state of the previous tutorial) |
| `steps/step_01_a_dark_facility` | Step 1 - A dark facility |
| `steps/step_02_everybody_sees_it` | Step 2 - Everybody sees the light |
| `steps/step_03_where_they_look` | Step 3 - The light points where we look |
| `steps/step_04_the_battery` | Step 4 - The battery |
| `steps/step_05_stamina` | Step 5 - Stamina |

## Controls

- To play with several windows: Debug, Customize Run Instances, Enable Multiple Instances, set the count (2 to 7), OK, then press F5.
- Type a name, then press Host in one window and Join in the others. The address field holds the host's IP address, and 127.0.0.1 is this computer.
- Tick Bad connection before Join, and that client plays through a lag: every packet waits at least 0.15 s each way, and one in 20 is lost. The numbers are exported in lag.gd.
- In the lobby, a joined game presses Ready. Start is in the host's window only. A player can also join while a run is on.
- E takes the piece of scrap you look at, and at the terminal in the ship it sells the scrap that lies on board. G drops the piece in the hand, and the mouse wheel changes the slot. On a gamepad: X, B and the two shoulder buttons.
- W A S D or the arrow keys walk, and so does the left stick of a gamepad. F switches the flashlight (gamepad: Y), and Shift sprints from step 5 on (gamepad: press the left stick).
- Click into the window to capture the mouse, then the mouse or the right stick looks around. Esc frees the mouse.
- The dark facility and the flashlight come in `step_01_a_dark_facility`, the light that everybody sees in `step_02_everybody_sees_it`, the pitch in `step_03_where_they_look`, the battery that the ship charges in `step_04_the_battery`, and the sprint with the stamina in `step_05_stamina`.

## Tests

```sh
godot --headless --path . -s res://tests/run_tests.gd
```

## Support

Support the channel: https://ko-fi.com/phaix or https://github.com/sponsors/schemann

## License

Code and scenes: MIT (see LICENSE).
The scrap: Furniture Kit (https://kenney.nl/assets/furniture-kit), Factory Kit (https://kenney.nl/assets/factory-kit), Car Kit (https://kenney.nl/assets/car-kit) and Food Kit (https://kenney.nl/assets/food-kit) by Kenney (www.kenney.nl), CC0, see the License.txt in each folder of scrap/. The body of the toaster is painted red here (one material colour in toaster.glb). The pictures in scrap/icons/ are renders of these models.
The sounds, the click of the flashlight and the empty battery included: RPG Audio by Kenney (www.kenney.nl, https://kenney.nl/assets/rpg-audio), CC0, see scrap/sounds/License.txt. The bell of the terminal: Impact Sounds by Kenney (www.kenney.nl, https://kenney.nl/assets/impact-sounds), CC0, see scrap/sounds/CREDITS-impact-sounds.md.
The figure and its skins: Animated Characters Protagonists 1.2 by Kenney (www.kenney.nl, https://kenney.nl/assets/animated-characters-protagonists), CC0, see character/License.txt.
