# Quest Highlight - Changelog

## v1.1.2

**Release name:** Quest Highlight v1.1.2

### Fixed
- Glimmer covering words. On the "Job's done!" message she could sit on top of a long quest name. She now floats above the words, and very long names wrap onto a second line.

## v1.1.1

**Release name:** Quest Highlight v1.1.1

### New
- A short tour from Glimmer. Her first hello now has three quick pages: quest mobs, quest objects and items, and the minimap button and group marks. Click Next to go on or Skip to close it.
- See it any time. If you've already met her, type /qh glimmer to take the tour.

## v1.1.0

**Release name:** Quest Highlight v1.1.0

### New
- Meet Glimmer the firefly. She's the new face of Quest Highlight, and her tail glows in the highlight color you pick. She says hello the first time you log in, points at the preview on the settings page, cheers when a job's done and naps when the addon is off. Click her on the settings page and she'll talk to you.
- Holiday costumes. Glimmer has 12 costumes and her own words for each one: New Year, Winter Veil, Lunar New Year, Valentine's Day, St. Patrick's Day, Easter, Children's Week, Midsummer, Pirates' Day, Brewfest, Hallow's End and Pilgrim's Bounty (Thanksgiving in both Canada and the United States). Once a day during a holiday, she wishes you a happy one.
- Your choice. "Show Glimmer the firefly" and "Glimmer dresses up for holidays" on the settings page turn her or her costumes off.
- New commands. /qh costume tries on the next costume, and /qh glimmer shows her hello again.

### Changed
- Kill count in the middle. When there is no "!" or arrows beside it, such as when Questie marks the mob, the count now sits in the center above the mob.
- Easier to read speech bubbles. The words quest mobs call out are bigger and black, in a slightly larger bubble.

### Fixed
- Preview on the settings page. The "!", arrows and kill count were drawn behind the settings window, so they looked dark and sat under the words. They now show in front, in full color, in their own spot to the right of "What's new".

## v1.0.9

**Release name:** Quest Highlight v1.0.9

### New
- Pick your group's color. A new "Group color" choice on the settings page sets the color for mobs your group needs and you don't. Turn on "Mark mobs my group needs (Beta)" to use it.
- See who needs it. Mouse over a mob to see which group members still need it. If Questie already lists them, nothing is added.

### Changed
- Clearer Questie setting. It now reads "If you prefer, Questie markers instead" and is ticked unless you also want our "!".

### Fixed
- Double sound with Questie. If Questie's quest complete sound is on, Quest Highlight stays quiet and only shows "Job's done!".
- Doubtful marks. When the game hides a quest's details on a mob (this happens in dungeons), no mark is drawn from them.

### Known limits
- One color covers the whole group.
- If you pick the same color as your own, a different one is used so you can tell them apart.
- In dungeons the game often hides details, so group marks may not show there. The settings page says this too.

## v1.0.8

**Release name:** Quest Highlight v1.0.8

### Fixed
- Missing "!" with Questie. Version 1.0.7 left out our "!" on every quest mob if Questie was running, even mobs Questie had no icon for, including in dungeons. Now it's only left out when Questie really has an icon on that mob.

### Changed
- Room for threat highlights. While a mob has you on its threat list, the glow and brackets around its health bar are hidden so threat colors show clearly. The "!" stays, and the glow comes back afterward.
- Bigger "!". It is larger to start with, and the size slider still makes it smaller or bigger.
- New look for the "!". A smoother, rounder shape with a dark outline, a shine and a soft glow, in whichever colour you pick.

## v1.0.7

**Release name:** Quest Highlight v1.0.7

### Fixed
- No more double "!". When Questie also puts its quest icon on a mob's nameplate, Quest Highlight now leaves out its own "!" so the two don't stack. Your glow or brackets and your kill count still show.

### New
- Want our "!" anyway? Tick "Show the "!" when Questie marks mobs too" on the settings page, or type /qh icon.

### Known limits
- The arrows style isn't changed. If you picked arrows, they still show next to Questie's icon.

## v1.0.6

**Release name:** Quest Highlight v1.0.6

### Fixed
- Highlights with nameplate addons. Addons such as Threat Plates and Plater replace the game's nameplate, so the highlight was being put on the hidden one. It now goes on the nameplate you actually see.
- Markers when you click a mob. They are now redrawn when you change target and are kept in front of target arrows and borders.

### Changed
- Bigger "!". It is larger to start with, and the size slider still makes it smaller or bigger.
- /qh check now says which nameplate it found, to help work out problems.

### Known limits
- Not every nameplate addon has been tried in the game. If a highlight is missing, please leave a comment with the addon's name and what /qh check says.

## v1.0.5

**Release name:** Quest Highlight v1.0.5

### New
- Minimap button. Point at it to see your quests in this zone and what's left to do. Left-click opens the settings, right-click turns the highlights on or off, and you can drag it around the minimap or hide it.
- Kill counts on mobs. Your progress, like 3/8, now shows next to the "!" on quest mobs. You can turn it off on the settings page.
- "Job's done!" When you finish everything for a quest, a short message shows its name and you hear the peon's "Work complete". The message and the sound each have their own on/off option.
- Group help (Beta). Turn it on in the settings to also mark mobs that someone in your group still needs, in a second color. If you don't have the same quest, both of you need Quest Highlight v1.0.5 or newer, and your group member has to have been near that kind of mob first. It starts switched off and hasn't been tested with a real group yet, so please leave a comment if something looks wrong.
- Size slider. Make the "!", arrows, kill counts and speech bubbles smaller or bigger.
- New commands. /qh options opens the settings page, and /qh check tells you what the game says about the mob you have targeted.

### Fixed
- The right version number. The settings page showed v1.1.0 for the last update, which was really v1.0.4.

### Known limits
- In dungeons and raids the game hides which mob is which from addons. Group help and kill counts mostly won't show there. Your own quest mobs are still marked when the game says they're for your quest.
- Some quest items come from objects on the ground or only from bosses, so ordinary mobs in a dungeon may not be marked.

## v1.0.4

**Release name:** Quest Highlight v1.0.4

### New
- Pick your highlight style. Quest mobs can have the soft glow, brackets around the health bar, or bouncing arrows above their name. Glow is still the default, and the settings page shows a preview.
- Pick your color. Choose gold, green, blue, purple, orange or white for the highlights.
- Quest items in your bags glow. They use the same color as your mob highlight, and you can turn this off on the settings page.
- Quest mobs can call out to you. Tick the option on the settings page and a quest mob shows a small "Over here!" speech bubble for a few seconds when it comes into view. It starts switched off, only one mob talks at a time, and they stay quiet in combat.

### Changed
- A new "!" of our own. The marker above quest mobs is now our own design instead of the game's icon, so it can match your color.

### Known limits
- Styles and colors are for mobs and bags. Quest objects lying in the world still use the game's own sparkle, because addons can't draw on them.
- The bag glow works with the game's own bags. Addons that replace your bags may not show it.

## v1.0.3

**Release name:** Quest Highlight v1.0.3

### Fixed
- Quest objects now sparkle. Items you pick up for a quest, on the ground or on racks, use the game's own sparkle effect so you don't walk past them. Before this, many of them showed nothing at all.
- The sparkle stays on. Changing your graphics preset switches the sparkle off, so the addon turns it back on about a second later, or after combat if you are fighting.

### Changed
- Sparkles instead of outlines on quest objects. The game shows one or the other, never both, and the outline setting the addon used before was blocking the sparkle. The outline on your own character is not affected.

### Known limits
- The game decides which objects sparkle. Addons can't add the effect to an object the game doesn't mark.
- Quest givers can sparkle too. The game uses one setting for both.
- Sparkles need a restart to turn off. If you turn the addon off with /qh, the sparkles stay until you close and reopen the game.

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
