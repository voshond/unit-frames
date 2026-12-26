# UnitFrames ClickGrid

Experimental companion for WoW Forever (Interface `16001`). Requires
`UnitFrames`; settings use the existing load-on-demand `UnitFrames_Workbench`.
It provides party/raid healing groups with modifier click spells.

## Use

Enable this addon alongside UnitFrames. Open `/ufcg` for **Panel layout, auras & states**,
**Member frames**, **Member targets**, **Pets**, and **Click spells** under **Party & raid (ClickGrid)**.
Member **Buffs & debuffs** and **Indicators & states** links open their canonical
panel pages. Section scope labels distinguish member style from panel settings;
member targets keep their own independent aura and indicator controls.
`/ufcg bindings` opens click spells directly; `/ufcg on` and `/ufcg off` toggle
the panel. It also appears without a group by default; turn off **Show when
solo** to see it in groups only. Move its enclosing panel in Blizzard Edit Mode.

Install ClickGrid from the same release bundle as UnitFrames and restart the
client after adding it. For local builds and incremental updates, see the
[developer guide](../DEVELOPMENT.md).

## Defaults

A new profile starts with these on: **Out-of-range opacity** for members, the
debuff row with **Dispellable by me**, **Dispellable debuff glow**, **Threat**,
**Current target**, **Low health warning** and **Hide Blizzard party and raid
frames**. **Getting started > Extras** has switches for the panel and for
Blizzard's frames.

Profiles saved with v1.9.0 or older keep the earlier defaults, where these were
off, and so do strings exported with those versions. **Reset active profile**
and new profiles use the new ones.

## Implemented

- **Member role order** offers all six tank/DPS/healer orders, or the existing roster order.
  Sorting follows the fill direction, within each subgroup or across a flat raid;
  unassigned members come last and each role retains roster-index order.
- **Pets** offers Off (default), Separate group, or Inside member. Pets have an
  independent regular UnitFrame style. The separate section packs existing pets
  once each in owner roster order. Empty section space is reclaimed outside combat;
  combat additions retain secure capacity and bounds are corrected after combat.
  Inside member places the pet frame inside the member frame's border and
  padding, with a configurable **Gap to member** and **Pet side**. The member
  frame spans member and pet; **Width includes pet** keeps the configured member
  width (and cell and target positions) and takes the pet's space from it; pet columns span its inner height at their
  configured width, without scaling. Members without a pet stretch their bars
  over the pet's space, with no empty column or gap. Pet visibility updates
  this split during combat without resizing protected frames or moving targets. **Allow pet interaction** enables ClickGrid/Clique clicks and
  mouseover casts on the visible pet frame, with a distinct configurable pet hover
  colour and the pet's tooltip. Off keeps pet artwork mouse-transparent.
  Your own hunter pet shows its mood in the centre (**Pet mood icon**); the game
  gives no mood for other players' pets.
- Shared **Arrange bars > Columns** places health/power bars side by side, using
  **Column width** per bar and the containing frame's available height. There is
  no independent column-height setting. Standalone frame height follows its row
  height settings. Fill orientation and
  reverse fill remain independent. Portraits add a column beside the full bar
  block; their row-span/width-inclusion settings apply only to Rows. Auxiliary
  castbars, combo points and aura rows stay above/below; aura collapse is off in
  Columns. Text slots support 0°/-90°/+90° rotation. Member targets expose
  **No target text** for label, visibility, font, colour, placement and rotation;
  disable **Fit font to bar height** for an explicit font size.
- Secure party header (including the player) and forty-member raid capacity.
  Party panel bounds follow the current member count, including roster changes
  during combat; unused party rows do not reserve background space.
  Raid subgroups can be stacked in configurable columns, or use a flat grid
  with rows, columns and fill direction. Optional duplicate tank section.
  Flat-grid rows and columns are independent preferences: a 5 × 5 grid is
  valid. Larger rosters overflow into extra columns when filling down, or
  extra rows when filling across, without changing saved settings or hiding
  raiders. Raid panel bounds and titles cover only populated subgroups, packed
  in order (groups 1, 2 and 5 fill the first three columns), or only the filled
  flat-grid cells. Secure headers keep forty-member capacity: empty subgroups
  stay active in the slots after the populated ones, so a member joining an
  empty subgroup or overflowing the flat grid during combat still appears,
  untitled and outside the backdrop, until combat ends and the panel re-packs.
  Previews follow the same occupancy from their sample or live roster.
  The raid cells are created when you first join a party or raid, two per
  frame, so joining does not freeze the game. A party that becomes a raid in
  combat then shows every member at once, with buff and debuff icons. The panel keeps its party shape
  while the cells are created. If combat starts first, it keeps it until
  combat ends.
- **Group / column titles** under **Panel layout, auras & states**: editable party,
  tank and individual raid-subgroup/flat-column labels (Group 1, Group 2,
  etc., not one Raid title). Shared font, size,
  outline, shadow and colour; above/below placement, left/centre/right
  alignment, gap and offsets. Hiding titles removes their reserved space.
  The single enclosing backdrop excludes the outer title band, so headings
  hover outside it. No independent group backdrops are created.
- **Panel border** under **Panel layout, auras & states** controls the enclosing panel's
  border and background independently of the member bars. It inherits the
  shared appearance until overridden. Choose **Blizzard Raid** for the native raid artwork;
  **Content padding** controls the space around the members. Enable **Content
  padding per side** at the top of the section for independent left, right,
  top and bottom values. **Background inset per side** provides independent
  insets for the background, without moving members. Previous Panel layout padding is preserved
  automatically in these shared controls. Borders draw above the members;
  the background stays behind them.
- Member targets beside the bars, as tall as the member's bar, with independent
  target styling. Switch them on under **Member targets > Layout & border** (an earlier
  *Show member targets* panel choice is carried over). Existing
  UnitFrames health, shields, power, portrait, castbar, text, range, marker,
  font and border controls are reused rather than duplicated.
  Hidden targets keep their prepared secure buttons but stop unit watches,
  oUF element updates, native aura subscriptions and preview data updates.
  A member without a target shows a stacked **No / Target** state in the
  target bar's border, drawn beneath the secure button and revealed by its
  native unit watch, so it needs no combat updates.
- Five mouse buttons × eight Alt/Ctrl/Shift combinations, with separate
  friendly/hostile actions: cast, macro, target, assist, focus, menu or unbound.
  The **Click spells** grid fills the Workbench stage and shows each cell's
  friendly (F) and hostile (H) action with its icon and name. Drop a spell or
  macro from the spellbook, action bars or macro window straight onto a line
  (or click it while carrying one); clicking a line otherwise opens its
  **Friendly**/**Hostile** settings page, which has the same drop slot plus
  **Spellbook** and **Macros** openers (disabled in combat). Typed spell
  IDs/localized names and macro names remain available. Spells resolve through
  the client's spell APIs; macros are stored by name and resolved to their
  current index. Each spell has a **Spell rank**: *Highest rank* follows new
  ranks as you learn them, *This rank* keeps the rank the click casts now, for
  example to save mana. A drop starts with *Highest rank*, or with *This rank*
  when you drop a lower one. The grid shows the rank beside the name: `R4+` is
  the highest rank (now 4), `R3` is always rank 3; the tooltip says it in full.
  Bindings from older versions become *Highest rank* once if they hold your
  highest known rank; the others keep their rank. Unknown spells and missing macros retain saved intent and
  stay inactive. Spell/talent/spec/macro updates rebuild bindings outside
  combat. With Clique loaded, Clique owns clicks
  and this addon's binding editor does not control live actions.
- **Wheel and keys**: the same actions, modifiers and friendly/hostile split on
  the mouse wheel (up and down) and on ten keys. They work while the cursor is
  over a member, a member's target or a pet of the panel, also in combat;
  everywhere else, and in combinations without an action, they keep their
  normal job. Pick **Wheel**, **Keys 1-5** or **Keys 6-10** above the grid, and
  choose each slot's key under **Key** in the settings. They act on the press,
  mouse buttons on the release. A cell that hides gives the keys back at once.
  If a cell appears under a still cursor, move the cursor to use them.
- **Smart resurrect** (Click spells page, on by default): a left click on a dead
  friendly member, or on a member's target, casts a resurrection instead of
  the click's binding. Out of combat it casts the class spell (Resurrection,
  Redemption, Ancestral Spirit or Revive). In combat only Druids get one, Rebirth. Choose another
  trigger button and modifiers, switch either phase off, or type another
  spell for it. Spells cast by name, so the highest known rank is used.
  A secure pre-click wrapper decides when you click, so it works in combat.
  The trigger can also be the wheel or a key.
  Released ghosts and living members keep the normal binding. The grid's
  note shows the active spells.
- **Smart summon** (Click spells page, on by default): a Warlock's middle click
  on a living party or raid member casts Ritual of Summoning on them instead
  of the click's binding. The ritual acts on your target, so pressing the
  button targets the member and releasing it casts; the member stays your
  target. Set its own trigger button (a mouse button, not the wheel or a key)
  and modifiers, or type
  another spell. Dead members, units outside the group and the player keep
  the normal binding. Both smart casts are saved per character and
  specialization, like the bindings.
- **Announce in group chat** (off by default, one toggle each under Smart
  resurrect and Smart summon): says whom you cast on, with an editable message
  where `%t` is the member's name. It goes to raid, party or instance chat when
  the cast starts, so a failed click says nothing. Another cast on the same
  member within 10 seconds stays silent, and so do casts from outside the grid.
- Independent native buff/debuff rows, own-cast/dispel filters, timers,
  stacks, borders, duration limits and native sorting. The buff row is on by
  default with **My heals & shields**: your own heals over time, shields and
  heal procs (Earth Shield, Prayer of Mending), every rank, from the generated
  buff catalogue. Classes without heals see no buffs there. The debuff row
  shows up to three debuffs you can dispel, inside the bottom edge of the cell.
  To move it to another side, also set its **Offset Y** to 0. A saved filter
  choice is kept.
- **Healing buffs** (Workbench): pick a named buff set (**My heals & shields**,
  **Externals & defensives**, **Raid buffs**) and where it shows: outside the
  cell (top or bottom), inside (one spell per corner), in
  the aura bar under health, or as **Markers**, a ready set of colours, bars
  and icons for druids, priests, paladins and shamans. Live sample cards show
  every placement; the set leaves the other places when you pick one. Inside
  and Markers replace the buff markers you have.
- A centre icon for crowd control, big and external defensives (crowd control
  on top), mouse-transparent so hover and mouseover casts reach the member.
- **Buff markers** (**Buffs & debuffs > Buff markers**): up to eight per member.
  **Add marker** makes one; each has **Move up**, **Move down** and **Remove
  marker**. A marker shows one spell (picked by name with **Track a spell**, or
  as comma-separated aura spell IDs) or a whole buff set, always with every
  rank, cast by you or by anyone. It sits at a corner, an edge or the centre
  with an offset. The looks are an icon, a coloured square, a bar with the time
  left, a number with the time left, and a colour over the health bar. Where
  markers overlap, the first in the list is on top. When several buffs match,
  the one that ends first shows. Bars and numbers need a buff with a time
  limit. The three fixed slots of older profiles are now icon markers in the
  same places. Markers are for friendly buffs only, share the on/off state of
  the member's external aura icons, and take setup changes after combat.
- **Missing raid buffs** (**Buffs & debuffs > Missing raid buffs**, off by
  default): before the pull, a member's cell shows an icon for each raid buff
  that you can cast and that they miss. One key casts the next missing buff on
  the next member in range. Set it in the game's key bindings: **UnitFrames >
  Cast next missing buff**. The buff button shows that buff and its member;
  you can also click it, move it in Edit Mode or hide it. The icons start in
  the bottom left corner, which the heal markers leave free. **Getting started
  > Extras** has a switch for classes with raid buffs.
  - Pick the buffs to watch. A paladin picks one blessing per class.
    Thorns, Shadow Protection and Battle Shout start unwatched.
  - A group version (Prayer of Fortitude, Gift of the Wild, Arcane Brilliance,
    greater blessings) is cast when you know it, carry its reagent and at
    least three members in range miss the buff. The number is a setting. After
    a group cast, single casts cover the members it did not reach for 60
    seconds.
  - **Count buffs that end soon** also refreshes buffs in their last minutes.
  - Dead, offline and unseen members count as unknown. A member out of line
    of sight waits five seconds while the next one gets the buff.
  - The game hides buffs from addons in combat, boss fights and PvP. Icons and
    button hide there, and the key does nothing in combat.
- Role, leader/assistant, ready check, dead/ghost, incoming resurrection,
  summon, phase, threat and native private-aura anchors, subject to
  client support. Threat, the current target and dispellable debuffs each draw
  a halo, a line with a glow, inside the cell's edge and over its bars. Each
  has a ring of its own, the target outside and the debuff inside, so one cell
  can show all three. **Threat style > Soft glow** draws the threat around the
  cell instead, which needs space between the cells.
  **Dispellable debuff glow** takes the debuff type's
  colour while the member has a debuff you (or anyone in the group) can
  dispel, gated by a hidden native aura slot so it works in combat.
  **Current target** marks the member or pet you have
  targeted, in combat too, in a colour of your choice. The preview
  shows it on member 4.
  **Low health warning** (on by default, below 35%) glows around and tints the
  cell of a member with low health, in combat too, and never for dead or
  offline members.
  **Mouseover highlight** (on by default, colour configurable) is the unit
  frames' own frame-wide highlight, set per bar style (member, target, pet):
  it lightens the cell under the mouse, so you can see which member you are
  about to cast on. Pets default to a distinct cyan. Private auras sit inside the right edge by default
  (**Private aura position**), leaving the centre to crowd control.
- Ready check bar tints on member bars (**Indicators & states > Ready check tints & icon — Member style**): grey
  while waiting, then green or red, holding and fading after the check with
  the ready check icon. Without a group, **Preview only > Ready check** shows
  a sample check; Animated lets members answer in turn and fades out.
  The ready check icon uses the same state and fade as the bars, including
  when bar tinting is disabled; its existing indicator controls place it.
  Its shared default is a 22-pixel icon at the frame centre.
  Role, leader/assistant, ready check, dead/ghost, incoming resurrection and
  summon positions offer **Before
  name** (an enabled left-aligned Name text on the health bar), the frame
  centre, or any raid-marker border/portrait anchor (nine positions inside the
  portrait as well as on the border). Role defaults before
  name, ready check to the frame centre, and the others to the top border
  with the raid marker. Icons
  sharing an anchor form one group with the raid marker that leaves no gap
  for absent icons: edges and the centre keep the group centred, border
  corners and portrait corners grow inward, left/right edges run top to
  bottom. **Order** arranges each group (raid 1, role 2, leader 3, ready 4,
  dead/ghost 5, resurrection 6, summon 7 by default). Leader and assistant share one slot. Each icon
  has independent size, gap (the space after it) and offsets that nudge only
  that icon. Before name gives the name room for the icons actually shown.
  An ordinary unassigned role takes no space; opaque roles keep their slot,
  as does any icon whose shown state is opaque. The dead/ghost icon is a
  spirit icon both while dead and after releasing as a ghost. Missing portraits
  or a missing left-aligned name hide the corresponding placement. Incoming
  resurrection turns health-row text green by default; its text-colour toggle
  restores the configured colours, as does the end of the resurrection.
  Phase stays a fixed overlay sized by **Other status icon size**.
- Static/animated group samples up to forty members and a live bars/auras
  preview. Live previews intentionally omit status/private-aura indicators.
  Group previews automatically shrink to fit the Workbench stage, retaining
  the configured group positions and empty roster slots. The stage scale is
  an upper limit; fitting does not change the live panel's size or scale.
  Samples illustrate styling/filtering; native priority ordering remains
  authoritative in game, not the sample list order.

Visual settings share the UnitFrames AceDB profile in a separate `ClickGrid`
namespace. Click bindings are per character and specialization index and do
not change when switching visual profiles. Positions remain per Edit Mode
layout. Default unmodified left/right clicks target/open the menu; no healing
spells are guessed or automatically assigned. The smart casts are the only
default spells: resurrection on dead members, and summoning on living ones
for Warlocks.

Configuration is saved during combat and applied after combat. Existing
headers own roster assignment; configuration never selects spells from live
health, aura, range or cooldown data. Workbench group previews pause updates
during combat; switching entries defers native component cleanup until combat
ends. Group capacities are allocated before combat; previously selected
layouts retain hidden reusable frames for the session.

## Limits and release gate

In a new profile, **Hide Blizzard party and raid frames** (**Panel Layout**)
hides the native party frames, raid frames and raid manager while ClickGrid is
enabled. Changes wait until combat ends. Turning the option off or disabling the panel restores Blizzard's
visibility rules. While they are hidden, **Show group tools** (on by default)
puts a tab on the left screen edge in a group. It opens a drawer with target
markers, world markers (when the client supports them), pings, ready and role checks, a 10
second countdown, raid/party conversion and "Everyone is assistant". The
drawer also opens and closes in combat and remembers its state per character.
This is not yet a verified replacement. Action icons, items, communications, plugins and sound alerts remain future work.
Arbitrary spell-ID priority logic for restricted friendly debuffs is not
promised; native selection and private-aura presentation are used instead.

Offline tests do not prove visual correctness or secure combat behavior.
Before relying on the panel for healing, verify on the actual Forever client:

1. Solo, party and forty-member raid; subgroup/flat layouts, both fill
   directions, player inclusion and optional tank duplicates. Join/leave,
   subgroup/role changes, unit disappearance and vehicle replacement in combat
   must not create new addon widgets or produce taint/protected-action errors.
  Convert a party to a raid and back, in and out of combat, and pull a mob
  while the raid cells are still being created. Raise **Maximum tank slots** inside a raid.
2. Every modifier/button/reaction binding, mouse-release casting, override
   spells, spec/talent updates, unknown spells and Clique ownership. Spell and
   macro drops onto grid lines and settings slots (drag and click-carry),
   rejected item drops keeping the cursor, macro creation/deletion/renaming,
   the Spellbook and Macros openers and their combat lock, grid resizing and
   tooltips, and switching cells or Workbench entries after a drop.
   With a spell known at two ranks, that *Highest rank* and *This rank* each
   cast the right one, and that a rank learned at a trainer is cast and shown
   without a reload.
   Smart resurrect on dead members, member targets and released ghosts, in
   and out of combat, with each trigger button and modifier. Smart summon on
   party and raid members, that one click summons the clicked unit with no
   target or another target selected, and that the player and dead members keep their binding.
   Wheel and key casts over a member, a target and a pet, in and out of combat:
   one cast per wheel step and key press, camera zoom and action bars back
   after leaving, and no key held when a member under the cursor leaves in combat.
3. Targets appearing/disappearing, native buff slots, aura timers/counts/dispel
   colors, private auras, status transitions and opaque values during combat.
4. Full-health/damaged shields in both placements, style/theme/profile switches,
   queued combat changes and repeated toggles.
5. Workbench static/animated/live sources, entry switching and deferred cleanup;
   Edit Mode moving/snapping, panel dimensions and per-layout persistence.
6. Role ordering and role changes; pet summon/dismiss/death/replacement in combat,
   party growth with a pet section, owner reassignment and vehicles. Pet interaction
   versus owner click-through, Clique and distinct hover feedback. Rotated text
   direction/bounds and column layouts with shields, portraits, castbars and auras.
7. Missing raid buffs in a party and a raid: icons per member, the key and the
   button one member after the other, a member out of range and out of line of
   sight, the group version with and without its reagent and whom it reaches,
   a paladin's blessings, and pulling with the button armed. No blocked action
   may appear, and the key must stay silent in combat.

Run `luajit tests/run.lua`, `luajit tests/run.lua shields`,
`luajit tests/run.lua workbench`, and `luajit tests/run.lua clickgrid` from the
repository root. The mock suite covers configuration, layout capacity,
bindings, opaque threat/preview data, lifecycle and the embedded oUF header
initializer. It does not emulate Blizzard's full restricted execution engine.
