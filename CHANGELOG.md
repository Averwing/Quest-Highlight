# Quest Highlight - Changelog

## v1.0.2

**Release name:** Quest Highlight v1.0.2

### New
- Quest mobs now glow. Any mob you need for a quest gets a soft yellow glow around its health bar, along with the "!" above it, so it's easier to pick out in a crowd. Both disappear shortly after you finish that objective or drop the quest.

### Fixed
- Hidden nameplates stay hidden. If you turn enemy nameplates off, the addon no longer switches them back on when you log in or /reload. Want them back? Turn the addon off and on again with /qh.
- Safer "!" markers. The "!" is now attached to a different part of the nameplate, to avoid errors in World of Warcraft: Forever. It should look the same as before.
- Clearer notes in the game. The changelog on the settings page now mentions that v1.0.1 turned on "always show nameplates", which is why you may have seen more of them.

### Known limits
- The glow goes around the mob's health bar, not its body. Addons can only switch on body outlines that the game draws itself.
- Quest mobs need a visible nameplate. If you hide enemy nameplates, the glow and the "!" are hidden too.

## v1.0.1

**Release name:** Quest Highlight v1.0.1

### Fixed
- Quest markers now keep up with your quests. The yellow "!" appears or disappears shortly after you accept, finish or drop a quest, even on mobs already on your screen.
- Turning the addon off now clears the markers right away.
- Quest mobs can be marked before you fight them.
- Nameplates you hide stay hidden. The addon no longer switches them back on after every fight.
- Your outline quality is left alone if you have it set to High.

### Changed
- The addon now turns on "always show nameplates", so you will see more nameplates than before. Type /qh to turn the addon off and put your old setting back.
- It also switches on the game's older object outline setting, if the game still has it.

### Known limits
- Quest mobs get a "!" above them, not a glowing outline. Addons can only switch on outlines the game draws itself.

## v1.0.0

**Release name:** Quest Highlight v1.0.0

### New
- Keeps the outline on your character switched on.
- Turns on the game's outlines for quest objects.
- Shows a yellow "!" above quest mobs.
- Quest mob markers work in dungeons and raids, with their own on/off option.
- /qh turns the addon on or off, and /qh dungeon does the same for dungeon and raid markers.
- Settings page with the version number, on/off checkboxes and changelog.
