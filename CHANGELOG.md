# Changelog

Releases of the **Yorae Project**, a native PC port of *Breath of Fire IV*
(PlayStation, US release SLUS-01324) built by static recompilation. Versions
follow [semantic versioning](https://semver.org/), and the format follows
[Keep a Changelog](https://keepachangelog.com/).

Every option named below can be turned off. The catalogue after the releases
lists, in full, everything this project changes from upstream
[plaught-armor/bof4-recomp](https://github.com/plaught-armor/bof4-recomp)
(forked at `019605d`). What upstream already changes from the PS1 game is in
[docs/port-changes.md](docs/port-changes.md).

## Unreleased

Apart from the panel and the picture below, nothing here changes the game:
this is the repository, the project page and the community around them.

### Panel

- **A control changes the picture while you watch it.** With the Painel
  open the machine is stopped, and until now only what the conversion and
  the post do (colour, sharpening, CRT, vignette, scale) followed a slider:
  everything the renderer bakes while drawing (lighting, relief, rim,
  shadows, point lights, rays) stayed as it was until the Painel was closed
  and opened again. The held frame is now drawn a second time, inside a
  frozen-time pass, with the option as it stands, so the slider and the
  scene move together. Measured in the market (100c) with character shadows
  raised from nothing to full: with the redraw the picture under the Painel
  changes on the spot, and with `[window] live_preview = false` it is the
  same picture it was. The machine is put back exactly as it was
  afterwards, and the game goes on where it stopped.
- It needs **60 fps** (`[window] smooth_motion`) on, because the notes a
  pass replays are what that keeps. Without it the Painel behaves as
  before. `[window] live_preview = false` turns the redraw off on its own.

- **What the US release cut now has a section of its own.** Identify, the
  Dengeki store and the cut goods were scattered over the Field and Battle
  pages, where nothing said they belonged together or where they came from.
  They are now one section, **Cut from the US release**, in the panel's
  GAMEPLAY tab and a page of its own in the camp menu's Extras.
- The section opens with **What this restores**, a list that explains each
  one: Scias's Identify and the screen the port redrew for it, the Dengeki
  store and why its text is still Japanese, the village of Noritake that
  comes with it, the four goods the US shops never sold, and the censored
  scenes. Arrows scroll it, any other button goes back.
- It also carries a **Censored scenes** line, which is a statement and not an
  option: those four scenes are changes to the disc's files, applied by
  `bof4tools uncensor` with a patcher this project does not ship, so the
  panel reads the game's own file table and says whether the image in play
  holds them, and whether Emperor Soniel's death is among them.

### Picture

- **Two new picture options, both on by default.** **Upscale tone**
  (`[window] upscale_tone`) keeps an upscaled texture at the tone of the art
  it replaces, so a pack does not meet the game's own art along a lighter
  patch. **Full arena floor** (`[window] arena_ground`) carries the stage's
  earth over the ground the game fills with a blank patch, past what its 4:3
  view showed. Both are in the Picture tab, and turning either off gives
  back exactly what the port drew before.

- **The sun shapes the scene again.** Three changes that belong together,
  measured on the same frames each time (mean difference per pixel, 0 to 255,
  as Lighting goes from 0.5 to 0.95):
  - **The sun sits lower**, 40 degrees above the horizon instead of 55.
    Fifty-five is near noon, and noon light on a scene of decks, water and
    flat ground is flat by nature: it was the single largest reason the
    Lighting slider seemed to do nothing. Shadows are longer to match.
  - **A face lying nearly flat** is pulled toward the value its neighbours
    share, so that gentle low-polygon slopes do not break into hard light and
    dark triangles. That shared value was 1.0, which is no light at all, so
    on a map that is nearly all deck and water almost every face was pulled
    to unshaded. It is now the value a flat face would take: the triangles
    stay gone while the ground answers the sun.
  - **Warm and cool follow the sun**, not the brightness a face ended up
    with. The old test asked whether the shaded value cleared 0.97, which
    sits almost exactly on the value flat ground takes at the sun's own
    height, so lowering the sun tipped every floor to the cool side at once
    and sand went green. It now asks how much the face faces the sun, and
    crosses over smoothly, so there is no hard line across a curved surface.

  Together: the Wyndia harbour moves 9.3 levels where it moved 5.8, the pier
  9.0 where it moved 6.7, the desert town 21.6 and the wall town 14.1.
- **New picture option, Scenery shadows** (`[window] scenery_shadows`, 0 to
  1, off by default), in the Picture tab under "Sun blocked". A post, a
  roof, a palm or a crate now lays its own shadow on the ground. Until now
  nothing in the 3D scenery cast anything: every shadow the port drew came
  from a sprite, and "Sun blocked" only darkened sprite pixels, so a
  character walked into a building's shade while the ground under him
  stayed bright. With the option on, the painted ovals the game puts under
  scenery are taken out as well, because an oval beside a real shadow reads
  as a smudge.
  - The shadow is marched in the **frame pass** (`frame.comp scen_shade`),
    over the depths of the finished frame, and not where the sun's shade
    over a sprite is marched. It was first written at drawing time, beside
    that one, and there it could not work: the floor is drawn before the
    post standing on it, so when the floor's pixel asks, the post's depth is
    not in the buffer yet. Measured that way it moved 287 pixels of two
    million at the pier and 3291 at the harbour, all of them where the
    frame before happened to leave its depths. In the frame pass every
    depth is in, and the same scene moves 644891 and 255176 pixels.
  - Ten steps of 48 view units, each tested against a depth no more than
    220 units nearer. The sprite march reaches 1280 units and takes a
    surface as 900 units thick, which is a body; over the scenery that
    painted whole decks and roofs dark, because a roof's front face was
    read as reaching a thousand units down.
  - The step the march stops on is a hard line, and on open sand it showed
    as a stair. The start of each pixel's march is nudged by a dither, so
    the edge breaks into a grain instead.
  - Cost in light, with the HD-2D soft preset: the pier loses 5.2 levels of
    mean brightness, the Wyndia harbour 2.3, the desert town 3.1 and the
    wall town 5.7. Cost in time, over 1200 frames at the pier, run twice
    each way: 48.2 and 47.9 seconds off against 48.8 and 48.4 on, about 1%.
- **Cloud shadows in the field are a third of their old size**
  (`CLOUD_FIELD`, frame.comp). A mass was 3200 world units across, wider
  than a field map shows, so it covered the whole view at once and read as
  "the scene is dark" rather than as a cloud going by: measured at the
  pier, cloud and canopy together took 16 of 255 levels off the picture
  with no patch visible anywhere in it. Measured again after the change,
  the picture is about 8 levels brighter on every map tried, and the edge
  of a mass now falls inside the frame, which is what makes it move. The
  world map keeps its own, smaller factor. The wind already scales with
  the size, so the speed on screen is unchanged.

- **HD-2D soft** was retuned by hand, on the Wyndia harbour, and is no longer
  the full HD-2D scaled to 60%. Sprite relief drops to 0.1 and the sprite rim
  to 0.2, where the scaled values outlined every character; water reflections
  rise to 0.8 and heat haze to 0.4; anti-aliasing comes on, with a touch of
  CRT (scanlines 0.2, mask 0.5) and sharpen at 0.6; and the colour goes nearly
  flat, contrast 1.05 and saturation 1.1 with no warm tint, against 1.06, 1.12
  and 0.18 before. `presets/02 HD-2D suave.ini` carries the values, so the
  change reaches a player who already has the folder; the built-in copy in
  `options.odin` is now a case of its own rather than a scaling of HD-2D.
  The trailer reads the preset from the file, so it follows.

### Published

- The 33 shots on the project page were retaken with the current build. The
  old ones came from before the sun dropped to 40 degrees and before the
  scenery started casting shadows, so the page showed a flatter game than
  the one people download.
- The repository is public at
  [richenberg/yorae-breath-of-fire-iv-recomp](https://github.com/richenberg/yorae-breath-of-fire-iv-recomp),
  with the project page at
  <https://richenberg.github.io/yorae-breath-of-fire-iv-recomp/> and **v1.0.0** tagged.
- The repository was renamed from `yorae-project` to
  `yorae-breath-of-fire-iv-recomp`, so that the address itself says what the
  project is. The project's name does not change. GitHub redirects the old
  links; the page moved to the new address and the old one stops answering.
  The README's opening and the page's title and description were rewritten
  around "Breath of Fire IV recomp", and `site/sitemap.xml` was added.
- The project page has a Brazilian Portuguese version at `/pt/`, the whole
  page translated, with `hreflang` tying the two together and a language
  link in the bar and the footer of each. The script serves both: it takes
  the language and the path prefix from `<html>`, so the gallery's captions,
  the release dates and the two words it builds follow the page it is on.
- The page carries `SoftwareApplication` structured data and a `robots.txt`
  pointing at the sitemap, and the sitemap lists both languages.
- The screenshots were retaken with the retuned **HD-2D soft** preset. The
  page used to show the full HD-2D pass, which reads as too strong and too
  saturated once a shot is shrunk to a card, so every picture that says "as
  the port draws it" now shows the softer look. The pictures that demonstrate
  one effect on its own (water, torches, CRT, heat haze, the Cinema and Vivid
  presets) keep their own settings. `tools/assets/site_shots.py` holds the
  look in one place, so it follows the preset.
- The page is deployed by a workflow (`.github/workflows/pages.yml`) rather
  than from a branch folder: GitHub Pages serves a branch's root or its
  `/docs`, and the page lives in `/site`.
- A release now carries **YoraeSetup.exe**, built and attached by a workflow
  (`.github/workflows/installer-release.yml`) when the release is published,
  so a player downloads one file instead of the source archive. The exe is
  only the bootstrap: it fetches the source and opens the installer window,
  which builds the port on the player's own machine from their own disc, so
  nothing derived from the game is distributed. The page's Download button
  already picks that file out of the newest release by itself.

### Trailer

- **Still passes, with nobody walking, are in the raw folder.** Every other
  pass has the leader walking and the camera behind him. These four hold
  the view where it stands and let the scene live on its own: people going
  about, water running, fire, motes and the shadows that drift across. The
  pier, the cave, the fall and the harbour.
  - The ask was for passes that only turn the camera. The field camera does
    not turn: measured map by map, `r1` moves the view on the market alone,
    and a few degrees in from there the built ground ends in white. The
    pier, the cave, the fall, the harbour, the desert town, the wall, the
    village, the beach, the dunes, the forest and the temple all hold a
    fixed view and the button does nothing. The still pass is what the
    engine can give.
- **Every clip was filmed again on the current build.** The ones the last
  trailer was cut from were filmed before the sun came down to 40 degrees
  and the warm and cool rule changed, so the trailer was showing light the
  port no longer draws, while the page's photographs already showed the new
  one.
- **The trailer now opens on the game booting.** The filmed boot leads: the
  last shot of the opening animation in 4:3, the flash, and the port's own
  sides opening out to 16:9 across the title, with a second of the wide
  title before it goes. That is the real transition, made by the compositor
  on screen, and not an imitation of it. The beach pass keeps its place
  right after, as plain gameplay already in 16:9: its black bars would have
  played the same move a second time, which reads as a fault rather than a
  flourish. `--abertura` picks between the three, `jogo` (the default),
  `campo` (the beach with its bars, and no boot) and `ambas`.
- The folder of numbered pieces is cleared of the pieces a previous build
  left behind. One new piece at the front shifts every number after it, so
  the two builds were sitting side by side in the same folder with no way
  to tell them apart. `bruto/` and anything else in there is left alone.
- A comparison trailer is built by `tools/trailer/make_trailer.py`, which
  drives ffmpeg and needs no video editor. It opens on three cinematic cards
  (two darkened scenes under a line of text, then the wordmark), runs six
  comparisons where a lit seam sweeps the old picture away and leaves the new
  one, cuts a short montage of scenery, lists what else the port adds, and
  closes on the emblem and the address. It runs a bit over a minute at
  1920x1080 and 60 fps.
- The beach pass can open the trailer in 4:3 with the sides sliding out to
  16:9 over the game being played, which is what `--abertura campo` gives.
  In the game the compositor only opens them half a second after a video
  (`edges_open`), and there is no video in the middle of a field, so the
  pass is recorded in 16:9 and two black bars slide off it: what 4:3 would
  show is the middle of that same picture, so the result is what the change
  of shape would give, with no second video to line up.
- The game booting is filmed too, by `clips.py abertura`: the opening
  animation in 4:3 and, at the Start that skips to the title, the real
  sides opening. It leads the assembled trailer now, and the whole 21
  second take stays among the footage in `bruto/`. The capture cannot begin at the first picture, because the
  window is resized once during boot and ffmpeg takes a single size, so the
  cue is given after it has settled and after the Capcom logo, which is
  where the animation starts.
- The two sides of a sweep are at the same instant again. `xfade` starts its
  second input at that input's first frame, so the new side was jumping back
  by half the scene exactly where the seam crosses it. The second side now
  enters already cut to the moment of the seam.
- Every scene is now recorded at twice the length, for whoever edits the
  footage afterwards. The second half is the first with its directions
  swapped, so the leader walks back over the same approved ground instead of
  wandering off a map's built part. The assembled trailer still uses up to
  twelve seconds of each scene (`--cena-max`), and the full takes are copied
  into `bruto/` beside the numbered pieces.
- Almost everything the trailer compares is now played footage. What is left
  as a pair of stills is the dialogue box: the disc's bitmap font against the
  same line redrawn in TrueType (`ttf-off`, `ttf-on` in
  `docs/capturas/site`). The text does not move, so filming it would show
  nothing a picture does not.
- The played scenes: the market as the PlayStation drew it against the port,
  a fight with and without the HD-2D pass, the cave by the fire and the pier
  on the water in three columns, sunlight coming down through the gap,
  drifting cloud and canopy shadows with leaves falling, heat haze over the
  desert, and the CRT filter in the desert town.
- A scene played in the game can go into the trailer in place of a pair of
  stills: `tools/trailer/clips.py` records a session and plays it back twice,
  once plain and once with everything on. Both runs load the save by the same
  autopilot script and start the recording, the playback and the video where
  the field appears (the pilot's new `record` and `replay` commands), so a
  loading screen that costs a different number of frames on each run no
  longer throws the two sides apart. With one frame per emulated frame, the
  two videos come out the same length and the same moment sits on the same
  frame of each.
- The scenes are shown with the **HD-2D soft** preset, the middle setting of
  the panel, read straight from `port/presets`: the trailer shows what a
  player picking that preset gets, and changing the preset changes the
  trailer. The full HD-2D pass was too strong on moving pictures.
- Three columns of the same scene, as console comparisons do it: a clip with
  three sides (plain, HD-2D, HD-2D with the extras) also comes out as one
  video of three vertical slices running together, each named in a black
  strip under the picture.
- The look is plain on purpose: white on black, and nothing written over the
  game but the labels in the strip. The cards of text are set in **Playfair
  Display**, the project page's own display face, and the small labels over
  the picture stay in Inter, where being easy to read beats being pretty.
- The strip that carries a caption and its two labels is **translucent and
  sits over the picture**, not below it: the game fills the whole frame and
  the strip only darkens the sliver it covers. The three-column clips do the
  same, and their slices are now cut from the video at its own size, pixel
  for pixel, with no scaling at all, which is what lets the CRT mask and the
  pixel-art scaler show in a column 634 pixels wide.
- A side recorded in another shape is **fitted, not stretched**: the
  PlayStation side of the opening comparison is 4:3 and used to be pulled
  out to 16:9, which made it fat and soft. It now keeps its shape, with
  black at either side.
- A scene carries the moves the pilot plays after the cue (`moves`), so a
  take that came out badly is re-recorded by editing those lines instead of
  playing it again by hand. The cave scene walks to the fire, the fight runs
  eleven seconds so the seam falls between blows, and the market keeps the
  camera still, because a few degrees of turn there face an empty white
  corner of the map.
- The third column is everything at once: the scene's own extras, and on top
  of them the CRT filter, the pixel-art scaler, CAS sharpening and
  anti-aliasing. At the values a preset uses, that column was a copy of the
  one beside it.
- The closing montage is played footage, not stills: `clips.py show` records
  one short pass of a place with everything on, and the slow zoom now runs
  over the game moving. The temple is left out of it, because the leader's
  sprite comes out black on that map.
- Scenes and labels carry both languages, so `--lang` changes the words in
  the three-column clips too, and the default is English.
- Besides the mp4, the build writes a folder of numbered pieces and
  `trailer.xml`, a timeline in FCP7 XML that Premiere, DaVinci Resolve and
  CapCut open with the cuts already in place, for anyone who would rather
  finish the cut in an editor. `--no-edit` leaves it out.
- The script writes English or Portuguese (`--lang`), takes a soundtrack to
  lay over the cut (`--audio`), and has a `--quick` mode for a rough preview.
  Every piece is encoded with the same settings and joined by the concat
  demuxer, so the join costs nothing in quality. The built file is not in the
  repository, and `tools/trailer/_build/` is ignored.

### Interface art

- The words painted into the interface art are erased by a tool now, not by
  hand. With the TrueType font on, the port redraws a word over the picture
  it came from, so the painted one has to go, or the two show through each
  other. `tools/assets/ui_clean.py` takes the boxes the texture dump writes
  beside each sheet (or, where there are none, the port's own label table),
  and inside a box it tells a letter from what it sits on by shape rather
  than colour: a patch of one colour that is broad, or that runs the whole
  way across the region, or that is a long thin band, or that holds a quarter
  of it, is the plate; nothing at all is never ink; the rest is a letter.
  What the letters covered is read back along the row and then the column, so
  a gradient, a border or a bar crossing the box survives.
- 93 pictures cleaned this way, taking the folder the game loads from 26 to
  118. The tool was measured against the 27 that had already been cleaned by
  hand: 11 come out pixel for pixel the same, 6 needed no change, and the
  rest differ in the colour chosen for the hole, not in a word left behind.
  The dialogue font's own sheets are left alone, since the TrueType letters
  are drawn from them.
- The art itself is not in the repository, because it is derived from the
  game's own: the tool rebuilds the clean set from any player's dump.

### Writing

- The em dash and the semicolon are gone from the prose of the README, the
  contributing guide and the project page, along with the two run-on bullets
  that held them (restored cut content, and the setup steps), which are lists
  now. The same pass went through the Discord posts.

### Project page

- **Every screenshot retaken, and the cave pair put on a tile of its own.**
  The pictures in the tree were drawn before the battle floor's tone fix, so
  a scene with a pack loaded is a touch lighter now and the battle's own
  picture no longer carries the pale band at its right edge. The cave pair
  was worse than stale: map 1026 had no picked tile, so each run looked for
  one again and the framing wandered. It had landed on 8,8, with the leader
  at the edge of the lit ground and half the frame in black. It is now
  12,12, the tent and the fire with the leader between them, written down
  like the other picked tiles so it never moves again.

- **The temple's picture no longer shows a black cut-out where the
  character should be.** The tile the shot stood on, 16,16, puts the leader
  on a roof, which is scenery and not floor: standing there the game gives
  the character no light at all and draws a flat black silhouette against
  the lit temple. It is not the port drawing it, and the sprite light has
  nothing to do with it: with every effect at zero, and again on the
  software renderer, the figure is the same black. The shot now stands on
  12,12, the platform with the green seal, where the leader is drawn in
  full.

- **The camp menu became a comparison too.** It was the one shot of text on
  the page with no slider under it: a single picture of the menu already in
  TrueType, with nothing to hold it against. Now it is the same menu twice
  in the same frame, the disc's bitmap font on one side and the redrawn one
  on the other, which also shows the art behind the words cleaned of the
  words baked into it. On both pages.
- **Bitmap against TrueType** is a comparison of its own in the gallery, the
  twelfth pair, placed just before the one on the two languages. The same
  shopkeeper's line is shown twice in the same frame, first in the disc's
  12 pixel bitmap font and then redrawn from a font file. It is the pair the
  page was missing: every other shot of text already had TrueType on, so a
  reader had nothing to compare it against. On both the English page and the
  Portuguese one.
- The three cards on filters, presets and resolution scale moved out of the
  feature run and into "Every comparison, and the full list", where the rest
  of the catalogue is. The two shots they repeat there, the CRT one and the
  heat haze one, were dropped from "On their own", which now holds the battle
  and the menu.
- The CRT screenshot showed no CRT. `tools/assets/site_shots.py` took it with
  `crt_selective = true` and the mask at 0.8, so the mask fell only on 2D
  pixels and that scene has none worth seeing; and even with the mask on
  everything, one screen pixel of grain averages away to nothing when the
  frame is shrunk. The shot is taken with scanlines and the mask over the
  whole picture now. The mask is still one screen pixel wide, so it shows
  only when the picture is opened on a screen that gives it close to its own
  1920; shrunk to the page's width the grain averages away and the grade is
  what is left. The line under the pair says so.
- The CRT is a comparison with a seam to drag now, `crt-off` against
  `crt-on`, in the run with HD-2D and the rest, rather than a card with one
  picture. The card it replaces also named CAS, FXAA and the pixel-art
  scaler; the pair's line names them.
- `tools/assets/site_shots.py` grew a `crop` option: it keeps a box of the
  frame and blows it back up pixel for pixel, for a filter whose grain would
  not survive being shrunk. Nothing uses it; the CRT pair was taken that way
  for a while and reads the whole frame again.
- The cover is now a single centred column: the dragon emblem leads as a
  crest, with the wordmark under it, and the seam falls from the top edge
  into the diamond above it instead of dividing two columns.
- Buttons redrawn: the corner is cut rather than rounded, the hover fills
  the button from the floor up instead of recolouring it, the download
  carries the seam's own diamond, and keyboard focus has a ring of its own.
- The download sits above the release facts, so it is on screen without
  scrolling at 1440x900.
- The Discord is reachable from the top of the page: a fourth button in the
  hero and a link in both navigation bars, so it is one click away at any
  scroll position instead of only in the footer. "Source on GitHub" shortened
  to "GitHub" so the four buttons still sit on one line.
- The gallery was rebuilt. Six of its pictures were packed from broken
  renders (one came out almost black), eight had no web copy at all, and the
  camera stood on empty ground in several more: the shot tool judged a spot
  by how bright it was, so a lit expanse of field and sky scored full marks.
  It now judges by light, edges and colour variety together, remembers the
  spot it chose so a before/after pair cannot drift apart, and the two halves
  of each pair come from the same place. The water pair moved to the pier,
  where there is open water to mirror.
- An enlarged picture says what it is of. The lightbox printed a caption
  and nothing else, so a pair opened full size read "Drag the seam to
  compare" with no hint of which comparison it was. Each enlarge control
  now carries the heading of the block it belongs to, read from the h3 of
  its feature, pair or card with the section's own h2 as the fallback, and
  the dialog sets that above the caption. The gallery's shots were given
  names of their own, and `gallery.json` takes a "title" if one is ever
  written there.
- A new section, **Everything**, between the features and the gallery. The
  features section keeps the four comparisons that carry the most, and this
  one holds all ten the shipped shots can make: the disc against the port,
  4:3 against 16:9 and against 21:9, HD-2D, torches, water, god rays, the
  Cinema and Vivid presets, English against Portuguese, and the panel in
  either language. Each one has a name above it and a line saying what it
  is for. Under them the whole of what v1.0.0 adds, in eleven groups taken
  from this file. The sections after it are renumbered and both navigation
  bars carry the link.
- Four of the page's alt texts were written from this changelog rather than
  from the pictures, and described the wrong place: the god rays pair is a
  jungle path by the shore, not the shallows, and the preset pair is a
  temple platform, not a plaza.
- The name sits over the enlarged picture now, on a strip of its own, with
  the description on the strip below it, rather than the two stacked
  together under the frame, where the name read as a first line of the
  description. The picture gives up 6vh of height to make room, and an
  enlarged pair the same, so the three still fit in the dialog's 94vh.
- **Everything** gained the four pictures that have no before and after to
  hold them against: the CRT filter, heat haze over the desert, a battle
  with the redrawn HUD, and the camp menu in TrueType. Without them the
  section claimed to be the whole of it while the CRT, among others, was
  only a line of text. Its written list gained the hidden Cheats tab and
  the documentation.
- The CRT picture was captioned as the mask over the whole picture, which
  is not what it shows. `tools/assets/site_shots.py` takes it with
  `crt_selective = true`, so the scanlines fall on the 2D layer only, and
  in a frame of open scenery that leaves the passer-by carrying them alone.
  The caption says so now.

### README

- A centred header (emblem, badges, the four links that matter), a table of
  four before/after shots, and the upstream build guide folded into a
  `<details>` block instead of running loose below the project's own text.
- **Known issues**: a table of the nine things still rough (battle shadows
  over sprites, sprite lighting flicker, menus out of place at some aspect
  ratios, words still drawn as the original low-resolution art, the frame
  rate in the crater cutscene with a texture pack, dark edges from upscaling,
  the CRT square, a missing patch of scenery, and one Portuguese item name
  run together), each with where it shows and what to turn off meanwhile.
  Better that a player reads it here than finds it alone.
- A **Getting help** section: Discord for questions, issues for bugs.

### Repository

- `.gitignore` lets `site/` and `.github/` through. Without them neither the
  project page nor the release workflow would have been published, and the
  README's pictures would have been broken links.
- Debug captures, raw correction material and the launcher art stay out. The
  29 full-size PNGs behind the page's pictures (77 MB) stay out too: the game
  is installed by Code > Download ZIP, so they would ride along in every
  download. The page ships the 5.5 MB of WebP in `site/shots/`, and only
  `docs/capturas/site/tiles.tsv`, the recipe that places the camera, goes up.
- `.github/skills/` stays out as well, and now its `agents/` and `hooks/`
  with it: 2.3 MB of a design-review agent's own tooling that only works with
  the tools used here, nothing to do with the port. The workflows, the issue
  templates and the pull request template go up.
- The project's own working notes stay out: the autonomous work queue and the
  list of UI words still waiting on art are a log of attempts that names
  saves and folders which exist on one machine. The README's "Known issues"
  table is their public form.
- The game's previous icon (`port/assets/icon/antigo/`) stays out.
- `port/gravar_sessao.bat` goes up, and says in English as well as Portuguese
  what it records: it writes a session that can be replayed frame for frame
  here, which is the difference between a bug report that can be fixed and
  one that cannot.

### Contributing

- `CONTRIBUTING.md`: how to write a bug report that can be acted on (a photo
  from F12, the whole `bof4.ini`, where in the game, whether it survives with
  the options off, the machine), how to record a session, what makes a
  suggestion likely to happen, and what a pull request has to clear: it
  builds, the tests pass, anything that changes the game is an option that is
  off by default, and a line goes in this file. Portuguese is welcome.
- Issue forms for a **bug**, an **install or build problem** and a
  **suggestion**, each asking for what is needed up front. The chooser also
  links the Discord and the known issues. A pull request template with the
  same checks. Every one of them opens by saying that game files are never
  attached.

### Community

- A Discord section for the project: its own category and channels, a role
  handed out by onboarding, and a release announcement workflow
  (`.github/workflows/discord-release.yml`) that needs a `DISCORD_WEBHOOK`
  secret to speak.
- Two more project categories in the same server, Drapy and Stream2Local,
  each private to a role of its own, each with an about post, a devlog, a
  release channel, help, suggestions and general.
- **Help wanted: finding bugs**, in the Community block of both project pages
  and under Getting help in the README. One person builds this port and one
  person tests it, so a lot of the game has never been played twice: a
  screenshot and the name of a map are a useful bug report. Asking plainly is
  better than leaving a player to assume someone else has already said it.

### Fixed

- **The ground outside the battle arena no longer comes out as a lattice of
  squares.** The cells past the stage all read one and the same 32 by 32
  patch of the stage's earth, so whatever is drawn on that patch is drawn
  again in every cell. The patch was being chosen as the plainest among
  those with *some* drawing on them, a rule meant to keep a page's empty
  corners, dark and blank, from being spread over the ground. On 080c that
  forced a patch carrying a dark smudge (a spread of 14.4 where the
  plainest earth of the page sits at 7.7), and the smudge came back in
  every cell: a regular grid of light and dark diamonds across the whole
  ground outside, which is the corner squares the fill was meant to remove.
  What tells a blank corner from earth is its **brightness**, not how plain
  it is, so that is the test now (65% of the page's own average), and the
  patch is then free to be as plain as the page allows. The stage's tone,
  which the fill is lifted or dropped to, is likewise averaged over the
  page's earth weighted by the cells each patch covers, instead of over the
  drawn-on patches alone. Each patch is also read once a walk now rather
  than once a quad. Two other patches were tried and are worse: the
  grainiest patch that is not lumpy came out as diagonal streaks repeating
  cell by cell, and matching the stage's shading as well as its art moved
  the result by nothing measurable, because the game draws those cells at
  its neutral 128. Measured on the recorded battle: the fill sits 4 levels
  under the ground beside it at the seam (62 against 66), the Vulkan
  traffic over the battle is identical byte for byte, and the 4:3 frame is
  untouched. Before and after in `docs/capturas/batalha-borda/`
  (`quadrados_antes_zoom.jpg`, `quadrados_depois_zoom.jpg`).
- **The battle floor no longer meets a pale half.** With a texture pack
  loaded, the ground split down the middle: the stage's dark earth on one
  side, a flat pale plane on the other, with a straight line between them
  that turned with the camera. Three things were wrong at once, and all
  three are fixed.
  - **An upscale lighter than the art it replaces.** The floor is a grid of
    84 quads of 32 by 32 texels, read out of two texture pages. With the
    pack unloaded the whole floor is even; with it loaded, the cells of page
    448,256 go from a mean of 84 to 130 while the cells of page 320,256 do
    not move at all, because that page's upscale never matches and never
    comes on. So half the floor was an upscale some 53 levels brighter than
    the art it stood in for, laid against the game's own art. Every pack
    image now carries a **tone**, the ratio between the mean of the art it
    replaces and its own mean, and the shader multiplies by it: the pack
    keeps its detail and gives up its drift. The ratio is held between 0.4
    and 2.5, and a channel the original barely uses is left alone. It also
    follows the palette, because the game fades a scene by rewriting the
    palette without touching the page: measured over the recorded battle the
    frame's mean went from 100.0 to 85.4, against 89.4 with no pack at all.
  - **The game's own blank filler.** One 32 by 32 patch, flat and almost
    featureless, is repeated 46 times around the stage, and those are
    exactly the cells of the pale band. Every one of those cells now reads
    one and the same patch of the stage's own earth, the plainest of them,
    lit by the one gain that carries that patch's average colour to the
    stage's average, and keeps everything else the game gave it: its place,
    its depth and the shading on its corners, which is what fades the
    ground out at the arena's edge. Without that gain the whole ground
    outside sits at the tone of the single patch it repeats, a tone off the
    ground inside. A patch is only taken for filler if it is flat as well
    as repeated, so real ground is never painted over.
    - **One patch and not the nearest one drawn**, which was the first try:
      with a texture pack loaded an upscale gives each patch far more
      contrast than the art it replaces, so cells reading different patches
      came out as a chequerboard of light and dark diamonds. And **the
      plainest patch**, because one with a bush or a stone in it shows that
      bush again in every cell.
    - Two more ways were tried and dropped. Rewriting the quads' colour
      instead, all to the stage's tone, throws the game's own fade away
      with it and leaves a flat slab a shade off the ground around it.
      Leaving the quads undrawn, for the clear colour to show through,
      leaves a straight edge where that colour meets the earth.
  - **The corner fill had frozen.** The colour that fills past the arena's
    corner, added the day before, is read out of a grid over the frame
    before, and that read was being cancelled by any small clear in the same
    frame: it updated twice in a whole battle and kept the first frames'
    pale colour. The grid is now kept between reads and the reads are
    counted, not the frames: 1705 updates over the same battle, and the
    corner went from `184,168,118` to `102,84,42`, the colour of the ground
    beside it. The colour is measured now, rather than read back off the
    picture, because out there the fill is most of what the picture shows
    and a tone once too light kept itself too light. It is measured on the
    arena's own rim, the filler cells as they are drawn, and not on the
    middle of the stage: the rim is already darkened by the game's fade, so
    the fill carries on exactly where the ground stops. Measured on the
    middle instead, the fill came out half again as light as the ground
    beside it and the arena ended in a pale wedge.

  Measured on the frame the split was found in: mean 98.1 before, 80.1 with
  the pack unloaded, 74.4 now. The 4:3 frame is untouched.

- **The battle arena no longer ends in a black wedge.** The game builds the
  arena for the PlayStation's 4:3 view, so at 16:9 or wider, and above all
  when a skill opens the camera, the screen showed past the floor's corner
  and the frame's black clear read as a hole cut out of the ground. In a
  battle the clear is now the floor's own colour below the horizon, dying
  away into black above it, so what the arena does not reach reads as the
  ground carrying on into the dark. The colour is read out of the frame
  before, so every arena brings its own and nothing is listed by map.
  Measured over the 1486 frames of the recorded battle, the near-black share
  of the top right corner fell from 0.053 to 0.008 at rest and from 0.407 to
  0.055 at its worst, and the 283 frames above a tenth became none. The
  field is untouched, pixel for pixel.
- **The 60 fps picture no longer flickers against the frame it copies.** On
  wood, railings and a boat's hull the whole frame's brightness alternated,
  one frame on, one off, with `[window] smooth_motion` on. The extra picture
  is drawn by running the game's own drawing again inside a frozen-time pass,
  and that pass ran inside the frame's own walk of the depth cache: its
  corners were looked up among the frame's filed vertices as well as its own.
  Where two vertices reach one pixel, a corner is matched by how close
  together the projections were filed, so the pass's own projections (the
  same count again, 5961 of them in the harbour) shifted the match: a few
  faces took another depth and sub-pixel, their normals changed with them,
  and the scene's light showed it. The pass now files under a tag of its own,
  which leaves the walk counter, and everything else keyed on it, alone.
- **Measured in Shikk harbour** (the map of the report), pixels that alternate
  one frame on, one frame off, and the mean step in the whole frame's
  brightness: **48870 and 0.221 before, 153 and 0.015 after**, against 1 and
  0.008 with 60 fps off. What is left is the four primitives of the one object
  the matrix blend interpolates on purpose, which is the in-between picture
  doing its work.

### Trailer

- **The battle scene no longer opens on the edge of the arena.** When a
  spell runs, the battle camera opens and turns, and at 16:9 or 21:9 the
  extra width shows past the ground the game built: a black corner at the
  top and the floor split into a darker and a lighter half. It is not the
  port: the same frame in the no-effects recording has the same split. The
  montage now measures rather than guesses. It decodes the scene small and
  grey, reads in every frame how much of the top-right corner is near
  black, takes the median as that scene's own normal, and starts the cut at
  the first stretch long enough where no frame goes past it, half a second
  after the last bad frame so the camera has settled. In the recording on
  hand that is frame 253 instead of 0, which steps over the first spell. A
  fixed offset would not have survived the next recording, where the spell
  falls wherever the fight's luck puts it.
- The scan is asked for per clip (`skip_offstage`, on for the battle) and
  `--sem-corte` turns it off.

### Interface

- **The cleaned plates were swept for words nothing draws again.**
  `ui_clean.py` takes a word off a plate so the port can redraw it in
  TrueType from `labels.tsv`; a plate cleaned without a row there loses its
  word and gets nothing back. New `tools/assets/ui_sweep.py` compares every
  cleaned image with the dump it came from, reads the boxes where they
  differ, and reports each box no row covers, writing
  `docs/projeto/ui-varredura.md`. Of the 98 cleaned images that have a dump,
  96 are covered row for row, one was not changed at all, and one differs by
  two single pixels, which are border, not letters. Twenty have no dump to
  compare against yet.
- The sweep follows the port's own rule rather than the file name's: for
  every label but a title one, `labels.odin` passes no CLUT and
  `replace_find` matches on the page alone, because the game draws the same
  plate with several palettes. Keying the sweep on the CLUT instead reported
  eight plates as bare, among them MEMORY CARD, Enemy(s), Menu and R1, all of
  which do have their row.

## v1.0.0, 2026-12-21

First public release.

### Picture

- **Real widescreen** from 4:3 to 32:9, including ultrawide, at any window
  size up to 3840x2160. The 3D view widens, the 2D layer keeps its shape, and
  the HUD is narrowed back so its text stays square. Menus and the title keep
  4:3 over their own backdrop.
- **Resolution scale** of 1x to 9x the PlayStation's 320x240, drawn by a
  Vulkan 1.3 renderer that keeps the picture on the GPU. 4x with smoothing is
  the default, 6x suits 1440p and 8x suits 4K.
- **HD-2D pass**: tilt-shift, scene glow, dust motes, warm grade and vignette,
  with soft and strong variants.
- **HD-2D lighting**: the 3D scenery shaded by its own geometry, a sun fixed
  in the world, automatic point lights from the game's own glowing draws
  (torches, campfires, braziers), torch shadows marched through the depth
  buffer, contact shadows where walls meet floors, body-shaped character
  shadows, rim light and relief on sprites, and sprites lit by the ground
  around them.
- **Sky and weather**: god rays standing on the real ground height, cloud
  shadows that follow the floor under them, canopy shadows, falling leaves and
  heat haze, each turned on per map by the map tag table.
- **Water reflections**: the scene mirrored in rivers, lakes and the sea.
- **Filters**: FidelityFX CAS sharpening, FXAA, a pixel-art scaler (EPX with a
  diagonal cut), CRT scanlines and aperture mask, and a "CRT on 2D only" mode
  that leaves the 3D scenery clean.
- **Colour**: brightness, contrast, saturation and temperature.
- **Picture presets** as editable files in `presets/`: HD-2D, HD-2D soft,
  HD-2D strong, CRT, Sharp, Cinema, Vivid, Soft, and Original built in. Saving
  from the panel writes a new file.
- **Smooth motion** at 60, 120 or 240 Hz, and a free third-person camera.

### Options panel

- An overlay on **F1**, or L3 / the Guide button on a controller, with mouse,
  keyboard and pad. Tabs: PICTURE, DISPLAY, SOUND, GAMEPLAY, TEXT, CONTROLS,
  ACCESSIBILITY and GUIDE. Keys 1-9 pick them.
- Every change is seen at once on the paused picture, so a slider can be
  judged while it moves. The box can be dragged aside to compare.
- The GUIDE tab holds the bestiary, the 33 achievements and the fishing
  records (all 30 kinds, with the points the game keeps).
- A hidden CHEATS tab behind `[cheats] enabled`: infinite HP and AP, max
  Zenny, one-hit enemies and room teleport.

### Text and translation

- **Brazilian Portuguese translation** of the game's dialogue, item, skill and
  enemy names, drawn in a crisp TrueType font at any resolution.
- Words painted into the art are redrawn too: the title screen, the world
  map's place names and legends, the battle HUD's commands and the save
  screen's clock. A redrawn word keeps the art around it instead of a plate.
- Portuguese names glued together to fit the game's name block are spaced out
  again in menus and messages ("ErvaMédica" to "Erva Médica").
- Subtitles for the opening movie's Japanese voice lines.
- Text size, and the panel in English or Portuguese independently of the game.

### Texture and video packs

- **Texture packs**: upscaled PNGs in `port/upscale/carregar/` drawn in full
  colour on the GPU, sub-texel precise, following the game's texture window,
  kept in GPU memory and loaded in the background while play goes on.
- **Collection without playing**: `tools/assets/collect_textures.py` runs the
  game over every map, dungeon fight, boss, spell and menu and writes each
  texture once, sorted into `cenario/`, `efeitos/`, `sprites/` and `ui/`.
- **F9 inspection**: saves the picture with a numbered box round every
  upscaled texture on screen and a file naming each one.
- **Opening movie**: frames extracted and upscaled frames loaded back.

### Audio

- The **PC release's soundtrack** (GOG MP3s) in place of the PS1 sequences.
- Positional sound: an effect leans to the side of the screen its object is
  on and fades with distance as the camera turns.
- Surround 5.1 upmix, folded back down on a stereo output.

### Restored and cut content

- The **Dengeki store** cut from the US release, reopened in a forest
  south-west of Mt. Glom.
- **Noritake's Town**, the test village, with its shop and Manillo.
- The **items** US shops stopped selling, and the **Identify** skill (Scias
  learns it at level 3).
- **Uncensored scenes**, patched in from the player's own copy of the
  "Breath of Fire IV Uncensored" patcher and the Japanese disc. Nothing is
  shipped here.

### Convenience and accessibility

- Turbo, hold-Start scene skip, instant doors and loading, seamless towns,
  faster text, repeat last battle action, quick victory.
- Photo mode (F10, F12 saves), FPS counter, a speedrun timer with LiveSplit
  autosplitter output, save anywhere and autosave.
- 33 local achievements, and RetroAchievements through rcheevos (the official
  129-achievement set), off by default.
- Battle info: each living enemy already met, its HP and its weaknesses.
- Battle and balance options: encounter rate, EXP and Zenny rate, enemy AI
  moods, combo rules, timed attacks and parries.
- Colour-blind correction, reduced flashes, camera shake off, text size.

### Install

- A **one-file installer** (`YoraeSetup.exe`) that fetches the source, picks
  the disc image, the GOG folder and the install folder, gets the Visual
  Studio Build Tools and the Odin compiler, recompiles on the player's machine
  and makes Desktop and Start menu shortcuts.
- Once installed it becomes the game's **launcher**: quick settings, Play, and
  importing saves from the Windows/GOG release or an emulator's card image.

### Documentation

- Player guides: `docs/painel.md` (every panel tab, option, default and ini
  key) and `docs/diferencas-do-original.md` (what changes from the PS1 game,
  and which changes are optional), both in Portuguese.
- Reverse-engineering notes in `docs/`, starting at
  [docs/README.md](docs/README.md).

---

# Everything this fork changes from upstream

In no particular order, kept as the work was done. The full catalogue with
status and notes (in Portuguese) is
[docs/projeto/melhorias.md](docs/projeto/melhorias.md), and the decisions
behind it are in [docs/projeto/adr/](docs/projeto/adr/).

## Documentation
- Player-facing guides in Portuguese: `docs/painel.md` (every Painel tab, section and option with defaults, ini keys, presets and controls) and `docs/diferencas-do-original.md` (what the port changes from the PS1 game, and which changes are optional).

## Install and launch

- Borderless launcher and installer (`Install.bat`, or the one-file `BoF4-Installer.exe` that downloads the source): picks the disc image, the GOG folder and the install folder, gets Visual Studio Build Tools (winget) and Odin `dev-2026-10`, recompiles on the player's machine, copies the game and makes shortcuts. Installed, it is the game's launcher: quick settings, Play, and Import saves (the Windows/GOG release's BOF4-NN.DAT converted into card 1, or an emulator's card image, the old card kept as a backup). New look (19/11/2026): warm black, gold-edged fields and buttons, a glowing gold Install/Play button, and the dragon emblem on the right (`tools/installer/emblem.png`, copied with the game). The backdrops live in `tools/installer/backgrounds/`, taken from `docs/LauncherBG` and resized. The installer uses the first, the launcher picks one at random, and a `background.jpg` still overrides them. Separate Desktop and Start menu choices, and the free space on the install drive. The Steam store art is no longer fetched.
- Executable icon (original art).
- README in English.

## Options panel (F1 or hold Select+Start)
- Picture presets now carry "CRT on 2D only" ("CRT so no 2D", `[window] crt_selective`), which they used to leave alone: the key stayed on behind every preset, so the CRT preset laid its mask on the characters, menus and text and left the 3D scenery clean, with no hint in the panel why. Every built-in preset sets it off. Turn it on afterwards for the 2D-only look (the preset then reads "Custom"). The files in `presets/` were rewritten with the key.
- Fixed big battlers' painted shadows (Gonghead) showing cut and faded at higher detail: their all-black parts were taken for the game's blob shadow and shrunk. Black texels of sprites no longer take relief, point lights or rim light either.
- The battle option that hides damage numbers is now called "Show damage" ("Mostrar dano"), and says that turning it off hides the game's own numbers.
- Sprite rim can be a soft-light blend ("Soft rim", `[window] rim_soft`, off): the lit edge brightens the art's own colour instead of turning it white.
- World map in widescreen: past the game's dark oval the wider picture showed bits of the map in the corners. They are now black, as the cleared screen is in 4:3. The black starts just inside the oval's edge, so the thin light rim of the game's stretched oval no longer shows (checked at 21:9 and 16:9).
- Faerie village (maps 081a-081c) tagged as forest: falling leaves and tree shadows there.
- Fixed a faint "HP"/"AP" showing inside the battle's name and menu boxes: a redrawn word was matched against boxes that tile a few texels through a texture window.
- "Seal thin cracks" (`[window] sub_nclip`, off by default): GTE NCLIP takes the exact projection's sub-pixel corners when whole pixels get a sliver's winding wrong, so thin triangles the game culled by rounding no longer leave cracks in high resolution (the canyon floor).
- Texture pack: a partly clear pixel of an upscaled picture over an opaque game texel now blends with that texel instead of with what lies under the polygon, so soft alpha edges no longer open holes (blue streaks of the canyon's backdrop through the Penhasco cliffs).
- Battle damage and healing numbers, and the HUD's HP and AP digits, are drawn from a finer TrueType map (8 samples a texel, was 4) so they no longer look jagged at high detail. `labels.tsv` takes a per-word `scale` column. With TrueType off nothing changes.
- With the TrueType font on and the texture pack off, the cleaned interface pictures (`upscale/carregar/ui/`) still load, so redrawn words no longer leave holes in buttons (memory card screen).
- A dragged Painel is no longer cut at the edges of the 4:3 picture: it can be moved over the sides of a wide window.
- FPS counter, timer and notices are half as big, and notices sit in the window's bottom-left corner instead of the 4:3 picture's.
- Picture presets are files in `presets/` (one each, file-name order, written with the built-in ones when the folder is missing), so they can be edited, shared or deleted. Original stays built in. The Painel's "Save preset" button writes the picture now as `presets/Minha N.ini`. `[preset.<name>]` sections of bof4.ini count too.
- A change made in the Painel is seen at once: the paused game picture is worked out again with the new values (move a slider and watch).
- Picture presets HD-2D soft and HD-2D strong: the HD-2D effects at about 60% and 150%, to find the sweet spot.
- Tabs regrouped: PICTURE, DISPLAY, SOUND, GAMEPLAY (battle, balance and enemies are sections of it), TEXT (TrueType font, text size, language, scene skip), CONTROLS, ACCESSIBILITY, GUIDE. Keys 1-9 pick them.
- Mouse: the wheel scrolls the list wherever the pointer is (3 lines a notch). Clicking the "<" of the chosen row lowers the value (it used to raise it). The scrollbar is twice as wide. Dragging the title bar moves the whole box, to compare the picture before and after a change.
- Picture presets: HD-2D adds 50% sharpening and turns heat haze off (presets now set heat haze). CRT has no scanlines (only the mask). New Cinema, Vivid and Soft presets. "Nítido" no longer shows mis-encoded.
- Renamed: "Detalhe" → "Escala de resolução", "Miniatura" → "Profundidade de campo", "Foco" → "Foco no líder", "Música do PC" → "Música em alta qualidade" (help names the GOG PC release).
- "Hold Start to skip" shows only once a scene has run 10 s (or while Start is held), no longer after every button press, in the window's bottom-right corner.
- The FPS counter and the timer sit in the window's corners (on a wide window, beyond the 4:3 picture).
- The Painel draws the symbols Inter lacks (□ △ ○ ★ ☆ ✓ ✕, arrows, the long dash) from a small subset of DejaVu Sans built in (`assets/fonts/DejaVuSans-Symbols.ttf`, license beside it): the Guide's hints and the achievements' stars no longer show as "?".
- Guide tab: a third page (Square after the achievements), the fishing records: each of the 30 fish kinds with its record in points as the game keeps it (the ones Gyosil's rank sums), caught ones first, names from the game's own item names (so in the game's language), the total on top.

- Overlay with tabs (Graphics, Game, Battle, Controls, Accessibility, Guide), mouse and keyboard, reset to defaults, Portuguese or English, Inter font.
- Presets: Original, Recommended, Custom (picture options are left out of presets).
- Guide tab: bestiary and achievements.
- Accessibility tab (colour-blind, reduce flashes, text size, camera shake). A scrollbar (click or drag) on tabs and Guide lists longer than the box. Picture presets (Original, HD-2D, CRT, Sharp, Custom) at the top of Graphics replace the HD-2D style switch. Values change only with Left/Right (or a click), Cross no longer toggles.

## Text and translation
- TrueType text has no shadow (the game's font draws one a texel right and down, and at high resolutions it read as a blur round the letters).
- TrueType text is drawn from a finer map (8x8 samples a texel, was 4x4): rounder letters at high resolution scales. The replacement map doubled to 32 MB to hold it (full, it silently dropped the redrawn words, e.g. the world map's in Portuguese). A full map is now logged.
- With TrueType text off, the texture pack leaves out the interface pictures in `upscale/carregar/ui/` (cleaned of their words for the TrueType redraw), so the game's own pictures, with their text, show. Turning the option on or off reloads the pack.
- The title screen's redrawn words are tied to their own art (labels.tsv art sums): they no longer appear as "ST/OPC" over the world map's Menu panel, which uses the same VRAM, and the panel's "Entrar"/"Acampar" legends show again.
- Translation extractor (`tools/translation/extract.py`): a control code's operand bytes are kept whole. A speaker code (`17 C 00`) ended the translated string at its 00 operand, so 2300 of the PT-BR table's lines (most dialogue opened by a speaker) held only the code and showed an empty box. Regenerating the table from the discs brings them back.
- Title screen copyright lines and world map words in TrueType (`labels.tsv`): the region banner ("Deserto do Sul"), the place names of both name atlases (the node bubble's and the lists'), the legends' words ("··Mapa", "··Acampar", "··Buscar"...) and the panels' Menu tabs. Portuguese names follow the translation's (Crash → Acidente). The copyright text stays the same in both languages. Room for replacement maps doubled (`REPLACE_WORDS`), which the name atlases needed.
- Battle HUD in TrueType: command buttons (Attack, Special, Use Item, Guard), Enter Command, Menu, Enemy(s), HP./AP. on the portrait and the turn order (1st). The save screen's play-time digits. Words drawn as flat screen polygons can be redrawn too.
- A redrawn word whose cleaned picture is in the texture pack shows that picture round its letters (no plate). Otherwise its plate covers the old word and the rest of the game's art (a button's body) stays. Multi-line words are stacked by the font's height.
- Redrawn picture-words no longer get a plate (a filled box hiding the old word) by default: a word that had one is drawn with an outline in the box's colour, as the game's letters are (light letters, dark stroke: Info, Next on the EXP screen). `[text] label_plates = true` brings the boxes back. `docs/projeto/ui-texto-pendente.md` lists the interface textures that still carry their words, to clean in the texture pack.
- Painel: its sliders follow the mouse (click or drag on the slider sets the value, on the option's step), and on a controller it opens with L3 (left stick click) or the Guide button (Xbox, PS, Home), at a press. Holding Select+Start no longer opens it: it paused the game or opened its menu.
- Fixed: pieces of the title screen's words ("ST", "OPÇ", "IO") showed in other menus (the world map's Menu panel, the EXP screen, battle). VRAM keeps the title's page after it, and later screens draw those texels through their own CLUT. A title word now applies only with the title's CLUT.
- Fixed (likely, not seen in game): TrueType letters ("SIO" of the title's PRESSIONE) over a battle sprite mid-animation (an Eye Goo). A redrawn word now applies only to a draw that starts at the word (within 4 texels). A piece starting inside it is other art reading the title's texels left in VRAM. Glyph sheets (taller than 24 texels) are drawn a letter at a time and keep matching.
- Fixed: with the CRT grille on, the widescreen sides of 2D screens (the title) came out as a flat blue left and pink right, framing the 4:3 picture. A side was the picture's outer column stretched, which carries one phosphor's tint. With the grille it is now the band's colour with the grille and lines laid over it.
- Fixed: black strokes on the widened sides of field maps in widescreen at higher detail (080f by the dry bush, 080c's bracket and stick). Lines were all treated as interface and pulled toward the 4:3 middle, but the field draws lines in its 3D world too (the desert's cracks). In the field's 3D scene lines now stay where the game puts them (the battle HUD's are still narrowed).
- Portuguese item and skill names glued together to fit the names block ("ErvaMédica", "EspadaDoRei") are drawn with their spaces in menus ("Erva Médica", "Espada do Rei", do/de/da/dos/das in small letters). Only strings of letters with a capital right after a small letter. In messages the name slots (code 7: an item got, a skill learnt) are spaced in place.

- Brazilian Portuguese translation from the PT-BR fan translation's texts (not its patch), item, skill and enemy names included. Game language chosen in the panel.
- Game text in a TrueType font (Mulish), title words in Crimson Pro, picture-words (menus, battle labels, HP/AP digits) redrawn in TrueType with the game's colours. Labels only apply over their own art (hash-checked). Words drawn inside a larger box (the battle gauge's Hp and Ap) are marked `loose` in `labels.tsv`, and a rectangle over several of them is drawn in pieces, each with its own word. The slash between numbers (301/301) is TrueType too. A word's plate is drawn only round the new word (as wide as it, not the old one). Outlines are round, so a letter's outline is not cut where its cell ends. A loose word keeps the box parts showing through its cell (the colours its surroundings show too). Where a redrawn word has no letter, a cleaned picture of the box from a texture pack shows (erase the old words in an image editor, keep the name).
- The battle option "Show damage" is now "Hide damage" (`[battle] hide_damage`, off = as in the original). The old `damage_numbers` key still reads, inverted.
- Battle commands (Attack, Special, Use Item, Guard) keep the dark stroke round their letters with cleaned button art (labels.tsv outline -4).

## Widescreen
- With TV lines or the CRT mask on, a plain side (the title screen's) takes the picture's outermost column stretched, lines and all: no box round the 4:3 picture and no stray dots copied from its edge. The sides are judged plain by the picture before the TV lines.
- Narrowed rectangles read only their own texel columns (the shader clamps each pixel's column to the rectangle): no more one-pixel red seams down the world map's panels, and no gaps between neighbouring pieces (the EXP screen's panels).
- Out of battle, the message box's see-through fill narrows with its frame: it no longer shows as a dark band past the box's right side.
- After a movie (4:3), the widescreen sides open out from the picture's edges over half a second, starting with the first lit picture (the title's Press Start), instead of the window jumping to its full width.

- Aspect (4:3 to 32:9 or the monitor's) and window size. The 3D view widens, 2D keeps its shape.
- Field and battles widened, their HUD narrowed back (rectangles stay rectangles so their TrueType text holds). Menus and title stay 4:3 with their own backdrop on the sides, or a plain colour when the edge is plain.

## Picture
- Characters no longer flicker between lit and shaded while standing still. The march that asks whether the sun is blocked, and the one for torch shade, read the depth buffer back over a fixed number of drawing walks. The game draws its frames into two buffers in turn, so part of what that window reached belonged to the other frame, and the answer flipped from one drawing to the next: on a jetty the party went bright, dark, bright. Each march now reaches back to the start of its own frame, however many walks that frame has, and stops there.
- Character shadows no longer blink. The sun-blocked test (`sun_occlusion`) was marched from every single pixel of the shadow and could take all of it away at once, so the answer changed from pixel to pixel and from frame to frame: on a stair, and wherever another party member walked through the march's way (a sprite lays its feet's depth over its whole silhouette). The shadow now asks once, at its feet, with three taps across as a sprite's own sun light already does, over the same window of drawing walks sun_occ itself takes (asking for the exact walk turned it on and off with the drawing order, since the ground in front of a character is drawn after it), and a blocked sun weakens the shadow instead of erasing it.
- The ground test that keeps a character's shadow off walls reads three rows down the screen instead of one and fades the shadow by how many of them say "wall", with a margin past the depth step. One row and a bare comparison called a tie a wall: on a facade, whose depth hardly moves over three rows, the step rounded to equal in some bands of rows and not in others, leaving stripes of shadow that walked with the camera.
- A torch's shadow is no longer a hard-edged streak at the feet: its blur radius started at zero there, so all 25 taps fell on one texel. It is laid over the finished picture without a depth test, which made that hard edge read as a stray line across the scene.
- "CRT on 2D only" now means the same picture on both renderers and across the whole window: the software renderer ignored it and striped everything, and in widescreen the sides took the scanlines and the mask even where the picture itself was spared, so the field showed a clean 4:3 inside a striped border. The sides now follow the picture, and the software path reads the pixel's own depth as the frame pass does.
- Scene glow and the glow of effects are added only to the scene: text, dialogue boxes and menus no longer get a halo (a coloured name like "Sarai" glowed).
- Depth of field (the old tilt-shift "Miniatura") blurs only the scene: dialogue boxes, menus and the HUD at the top and bottom of the screen stay sharp.
- Light on sprites darkens a character at most to 80% (was 55%): dark painted ground such as a cart's ruts, and the character's own shadow at its feet where the ground is sampled, no longer turn it dark.
- The "Sharp" window filter keeps hard pixels only when the picture is enlarged. When a fine resolution scale is shrunk into a smaller window (6x in a 1080-line window), it is smoothed, since nearest-pixel shrinking dropped whole rows and made text and edges jagged.
- Lighting: gentle slopes of the ground (mounds, dunes) are shaded much less, so at high strengths they no longer show as hard light and dark triangles.
- Dust motes are held to the world where there is ground under them (as the cloud shadows are): walking leaves them behind instead of carrying them along. Over the sky they keep to the screen.
- Grey, dim additive dust (footstep and running puffs) no longer counts as a glow (bloom of effects, scene glow) nor as an automatic light. Scene glow is off on the world map, whose bright parchment glowed all over.
- Automatic lights: the world map's glows no longer become point lights, which flickered over the map like a campfire.
- Cloud shadows on the world map are drawn at about a seventh of their size (it is a map, not a place). Elsewhere unchanged.
- Sky beams stand on the ground where their foot falls (a ledge below or above the leader), not on the leader's level. Floors more than 3 tiles off are ignored.
- New picture option "CRT on 2D only" (`[window] crt_selective`, off by default, Vulkan): the scanlines and CRT mask only where the picture has no depth (character sprites, sprite props, menus, text, 2D screens), leaving the 3D scenery clean.
- Torch shadows: with them on, scenery between a face and a torch or fire (a tent, a crate) holds back up to 70% of that light's added glow, by a march through the depth buffer.
- Cloud shadows on a floor lower than the leader's (a terrace below) are placed by the depth buffer instead of the leader's level, so they stay put on it.
- Sun blocked: the test is the mean of three points across the character (a penumbra), so walking into the shade darkens in steps instead of all at once.

- FidelityFX CAS sharpening. Brightness, contrast, saturation, temperature.
- HD-2D style: tilt-shift, scene glow, dust motes, warm grade, vignette. Focus under the fixed cameras (tilt-shift). Colour grade under every camera.
- CRT scanlines and aperture mask. FXAA. Pixel-art scaler (EPX with a diagonal cut). Sprites lit by the ground around them.
- HD-2D lighting prototype (Vulkan renderer): Lighting (`[window] lighting`, 0 to 1) shades the 3D scenery by its own geometry (each polygon's flat normal, from its corners unprojected with the GTE's projection) under a soft sun from the upper left, keeping the painted brightness on average. Sprite rim (`[window] sprite_rim`) gives characters a thin bright edge on the lit side. The HD-2D preset sets 60% and 50%. At 0 the picture is unchanged. The software renderer ignores them.
- Automatic lights (Vulkan renderer, `[window] point_lights`, 0 to 1, needs Lighting, HD-2D preset 70%): the game's own glowing draws (textured, additive, in the 3D scene: torches, campfires, braziers, battle spells such as Flare) become point lights that warm the ground, rocks and faces near them (reach by distance on screen, turned faces by their normal) and tint nearby characters, with no per-map marking. Only scene geometry and world sprites take the light: the HUD, menus, dialog boxes and text never do (a see-through panel still shows the lit scene behind it). Glows are clustered on screen, a light needs two frames in a row (one-frame sparks and screen-wide flashes are left out), fades in over about three frames and out over ten. A warm light that stays in place over a second (a fire) flickers gently on game time with its own phase. With Reduce flashes on, lights are at 35% and fade in over ten frames, and the flicker is much smaller. Also: the scene light was retuned (the ground keeps its painted brightness, faces turned away darken) and the sprite rim is now two texels deep. At 0 the picture is unchanged.
- Character shadows (Vulkan renderer, `[window] sprite_shadows`, 0 to 1, HD-2D preset 60%): every world sprite (field and battle characters and enemies, the ones taking the rim, never the HUD, menus or text) first casts an Octopath-style silhouette on the ground: a sprite's quads (characters are drawn as strips, battlers as parts) are held until the whole sprite is known, then each is cast with the sprite's own texels with its bottom edge kept at the feet and the rest squashed up the screen and leaned away from the sun, drawn as a soft darkening by the texels' opacity (a 3x3 blur that widens toward the far end, fading out with distance from the feet). It is queued just before its sprite and tested against the depth buffer like it (no depth written), so the character and anything in front cover it. The game's blob under the feet (recognised as an all-black textured quad) casts none and stays as the contact shadow. Known limits: on a wall behind a character the shadow can climb it. At 0 nothing is queued and the picture is unchanged. The software renderer ignores it.
- Sprite depth and grounded shadows (Vulkan renderer, only while `lighting`, `sprite_rim` or `sprite_shadows` is above 0, otherwise the picture is bit-identical): every world sprite the game draws through its sprite routine (field, town and dungeon characters and NPCs, field cutscenes, battlers) now carries the view depth of its anchor, the one point of it the game projects (the same projection its ordering-table depth uses), and its pixels keep that depth like the scenery's, so the lighting has depth for the whole scene (measured share of drawn scene pixels with depth: field 080c 99.3% to 100%, Sarai 94.6% to 100%, dungeon 040f 98.0% to 100%, battle 97.8% to 99.4%, and what is left in battle is the HUD). Character shadows use the anchor as the ground: all the parts of a sprite cast one shadow from the anchor's row (before, a character whose strips were drawn apart cast its legs, body and head as separate pieces, each from its own lower edge), and a jumping or flying battler or a floating part casts it on the ground under it instead of in the air. A sprite without an anchor falls back to the game's blob shadow under it when one is recognised, else to its lowest edge as before.
- The sun of the lighting is now fixed in the world (Vulkan renderer): its direction (55 degrees up, from the upper left of the field's usual camera) is turned into the view each draw with the game's camera rotation (`CAM_MATRIX`, which the battle builds the same way), so the lit sides of rocks and walls, the sprite rim and the character shadows stay on the same side of the world when the camera turns, in the field and in battle. Shadows now run along the ground away from the sun as the screen shows it (to the right and a little up from the usual field camera, toward the viewer when the camera faces the sun). With all lighting options at 0 the picture is bit-identical.
- Lighting limits fixed (Vulkan renderer, with all four options at 0 the picture stays bit-identical): character shadows keep an Octopath look from any camera angle (0.6 of the sprite's height on screen, their direction from the world sun but kept between 35% and 50% of the way up the screen, or at most 80% down, so never a long sideways streak nor hidden straight up behind the sprite). A shadow is drawn only on the ground (where the depth buffer gets nearer a few rows down the screen, while a wall or a standing object does not, so shadows no longer climb walls). A jumping field character's shadow stays on the ground at the game's blob shadow instead of rising with the anchor. Point lights add less where the pixel is already bright (an enemy inside a Flare pillar is no longer near white). World sprites and glows drawn as GP0 rectangles (only where the GTE projected a point under them this frame, sprite-sized, outside the interface CLUTs) take the rim and the point lights, and additive ones become point lights. Effects drawn without depth take one from their ordering-table bucket (a per-frame least-squares line bucket to depth from the polygons that have depth) for the point lights and their pixels' depth.
- Defaults: detail 4x with the smooth filter.
- Contact shadows (Vulkan renderer, `[window] contact_shadows`, 0 to 1, HD-2D preset 50%): soft darkening where walls meet the floor and around the feet of rocks, bushes and other scenery, from each pixel's full view depth (kept for the frame in the depth buffer while it is not testing depths) compared with 24 fixed taps around it in the final conversion. Only pixels with scene depth are touched (never the HUD, menus, text or movies), with no noise pattern, so nothing crawls as the camera turns. Field and battle only. At 0 the picture is unchanged.
- HD-2D shadows retuned: character shadows are a wider, softer body-shaped patch (1.3x wider round the feet, at least 45% up the screen, 5x5 blur growing to 4 texels at the far end). New Original shadow option (`[window] blob_shadow`, 0 to 1, default 100% = the game's look, HD-2D preset 40%, 0% hides it) draws the game's round shadow lighter and at 80% size while Character shadows is on (a jump still uses its place). Contact shadows twice as strong at the same setting (crease full from 1.2% of depth instead of 1.5%). Fix: the depth buffer's walk key wrapping (every ~18 minutes) now also empties the GPU copy, so no stale depths can match for a frame.
- God rays (Vulkan renderer, `[window] god_rays`, 0 to 1, HD-2D preset 40%): shafts of sunlight coming down from above the top of the picture, slanted away from the Lighting's sun (its side on screen), split into beams by a slow-moving low-frequency noise and spreading a little lower down, warm, strongest at the top and fading downward. Only the scenery is lit, and a march up each beam dims it where something nearer or dark stands in the way, so tall things cast shade into the shafts. Halved under Reduce flashes. Field and battle only, never on the HUD, menus, text or movies.
- Radiant glow (Vulkan renderer, `[window] glow_rays`, 0 to 1, off in the presets): the earlier "god rays", soft shafts streaming from the bright parts of the scene from the sun's side. An older config's `god_rays` value is carried over to it (and to the new god rays).
- Heat haze (Vulkan renderer, `[window] heat_haze`, 0 to 1, off by default and in the presets): the air shimmers a little, more toward the top and the edges of the picture and much less in its middle (about 12% there, where the party stands). Only the scenery moves (characters, text and menus stay still). On every map for now, with a hook to limit it to desert maps later.

## Upscaling
- Turning upscales on in play says "Loading textures..." and then how many loaded: the pack (~900 MB) loads in the background for a few seconds, and without a notice it looked as if turning it back on did nothing.
- Vulkan renderer keeps its planes on the GPU: what a draw leaves stays there, only the tiles the GPU lacks go up, and only the tiles the CPU then touches come back (CPU texture uploads go up as pixels, a 24-bit picture needs nothing back). The window's picture is read from the GPU. On the title screen at 4x, copies between CPU and GPU fall from about 22 GB to 1.8 GB per 1000 frames, with nothing coming back (`vk:` line of `BOF4_TRACE=perf`).
- Vulkan renderer fills rectangles (GP0 02) on the GPU too, so the planes no longer come back to the CPU for them: in busy title-screen stretches, all that still comes back is the frame shown in the window.
- Vulkan renderer's smooth-motion passes draw in place on the GPU, which keeps a copy of only the tiles a pass changes, instead of copying the whole picture to the GPU and back for each pass: in the field and in battle at 4x, copies fall from about 45 GB to 5 GB per 1000 frames (all of it the frame shown), and the game runs about 20% faster.
- Vulkan renderer: the sprites' ambient light (`light_sprites`) no longer reads the whole frame back from the GPU each present, only the 12,288 pixels its grid samples. At 6x during the opening movie, data read back falls from about 2 GB to 28 MB per 1000 frames (none after the first 1000), and in the field from a full frame to about 49 KB per present.
- New Detail option 8x (`[window] detail = 8`): the scene drawn at 8 times the PS1's resolution (2560×1920), for 4K screens. Needs about 1.6 GB of memory. With the Vulkan renderer the field and battle reach about 44 frames per second unthrottled on the test machine, so it does not yet hold 60 (see the next entry).
- New Detail option 6x (`[window] detail = 6`): the scene drawn at 6 times the PS1's resolution (1920×1440), matching 1440p screens. The hi-res target now takes any whole scale, not only powers of two: wrapping, tiles and the rasterizers' sub-pixel steps (corners taken 3 times finer at 6x) work in multiples of the scale, on the CPU and in the Vulkan shaders alike.
- With the Vulkan renderer the window shows the game's picture straight from the GPU (its own compositor for the picture, the widescreen sides, the on-screen display, menus and movies) instead of copying each frame to the CPU and back into an SDL texture. Unthrottled, in the field at 8x the game goes from about 53 to 93 frames per second and in battle from 51 to 75. At 4x the field goes from 102 to 142. `BOF4_CANVAS=sdl` brings back SDL's renderer.
- Vulkan renderer fills the screen's backdrop (a colour per row) by stretching one column instead of filling each row on its own: at 8x a fill went from about 4 ms to 1 ms.
- Vulkan renderer keeps the texture pack in the GPU's own memory instead of reading every upscaled texel from system memory across the bus: with the pack on, unthrottled, the field at 6x goes from about 76 to 105 frames per second and battle from 52 to 86 (8x: field 66 to 80, battle 62 to 70). Changes to which pictures are active are written into it before the next draw.
- The texture pack loads in the background, on several threads, while the game runs on with the original textures: the window no longer stops responding at start or when Upscales is turned on, and the 1531 images of the test pack take about 4 seconds instead of about a minute.
- F9 finds the upscaled textures on screen: it saves the picture to `upscale/inspecao/` with a numbered box round every place a texture-pack image is drawn, and a text file naming each number's PNG, so a texture that looks wrong can be traced to its file (Vulkan renderer). `BOF4_INSPECT_AT=<present>` does the same from a script.
- Fixed: with the Vulkan window the mouse pointed at the wrong place in the game and the Painel (positions were taken in window pixels instead of on the letterboxed canvas, as SDL's renderer used to convert them).
- Scanlines and CRT mask now also cover the widescreen sides of 2D screens (title, menus) when they are a plain colour or the menu's backdrop, lined up with the picture's and at its brightness (Vulkan window).
- New game icon (port/assets/icon).
- Texture collection sorted by kind: cenario/ (3D scenery, for an upscaler), efeitos/ (see-through effects), sprites/ (characters, enemies: pixel art) and ui/ (interface, portraits). Streamed animation slots skipped. One copy of each picture across maps (same name or same pixels, listed in _copias.txt) and tools/assets/copy_upscaled.py to give every name its upscale. Faster (half the cores, low internal detail), --redo and --dedupe.
- Texture pack: follows the texture window. Never draws where the game's texel is clear. Under an erased word it blends as the box round it does.

- Texture packs: upscaled PNGs in `port/upscale/carregar/` drawn in full colour on the GPU, rectangles and polygons, sub-texel precise, only while VRAM holds the art they were made from.
- Texture dumps as whole sheets (page + CLUT) named with the art's hash. Automatic collection over every map, dungeon fight, boss, spell and menu (`tools/assets/collect_textures.py`). Every disc texture block extracted for reference (`tools/assets/extract_textures.py`).
- Interface sheets with redrawn words, for cleaning by hand: `tools/assets/ui_guide.py` lists each sheet's words (TEXTOS.txt) and frames them (guia/). The dump records which words the game really drew with each sheet's art (`_palavras/`), so a page that shows other art with the same CLUT on another screen is not listed with words it does not hold.
- Opening movie: frames extracted (`tools/assets/extract_video.py`), upscaled frames loaded from `port/upscale/video/hd/`.

- Texture pack lookups follow the game's texture window (E2), so a frame tiled from a few texels (the Memory Card grid) is not drawn from the picture's other art.

## Audio
- Positional sound (`[audio] positional`, off by default, JOGO page Field): a sound effect tied to an object leans to the side of the screen it is on and fades with distance, as the camera turns (a host gain per SPU voice, the game's volumes untouched). On the field, the sounds the game ties to an object (fountains and the like). In battle, a sound that starts during an action follows the acting combatant as it runs to its target and back.

- The PC release's soundtrack (GOG MP3s) in place of the PS1 sequences.
- Surround 5.1 (`[audio] surround`): the stereo mix upmixed as a matrix decoder does (centre, subwoofer, delayed rear ambience). A stereo output folds it back down.

## Convenience and accessibility
- RetroAchievements (`[retroachievements] enabled`, user, token, off by default): the official set (game 11292, 129 achievements) through rcheevos v12.5.0 (`port/vendor/`, MIT, built by `vendor/build_ra.bat`, which `build.bat` runs once). Softcore only (the port is not a validated client). The game loads by the US disc's hash, so a patched disc still counts. Achievements are not checked while a cheat, the room warp, a debug warp or the autopilot is on. Server calls use the system's curl.exe on a worker thread. Unlocks show as on-screen messages.
- Battle info (`[battle] enemy_info`, off by default): at the command menu, a window with each living enemy already met in an earlier battle, its HP now and at most and the elements it is weak to, and a log of the last hits the enemies and the party took. Enemies met for the first time show nothing until scanned with Identify.
- Speedrun timer (`[speedrun] timer`, off by default): the game's own play clock (hours to frames, as the save keeps it) in the top-left corner. `[speedrun] livesplit` keeps that clock, the map and the game mode in a signed block of the port's memory for a LiveSplit autosplitter (`docs/livesplit/bof4.asl`). Nothing is sent anywhere.
- Hidden CHEATS tab in the Painel, shown only with `[cheats] enabled = true`: infinite HP (field and battle, a knocked-out member stays out), infinite AP in battle, Max Zenny (999,999), one-hit enemies (1 HP in battle) and a room warp (`warp_map`, hex map id: a save loaded resumes on that map, keeping its tile). All off by default. No achievement is earned while one is on.

- Turbo (F / R3), scene skip (hold Start), FPS counter, photo mode (F10, F12 saves), pause when unfocused exposed.
- Battle: R2 repeats last round's spell or skill.
- 33 local achievements (masters, combos, damage, dragons, fishing, faeries, level, Zenny, ending, platinum).
- Text size, colour-blind correction, reduced flashes. Minimap off by default.

## Uncensored scenes

- The installer takes the patcher's folder and, optionally, the Japanese disc (fields under "Uncensored scenes", or `-Patcher`/`-JpDisc`), and patches the image before recompiling with `bof4tools uncensor` (no Python needed, same result as the script, checked byte for byte).
- `tools/uncensor.py <patcher folder>` restores the scenes the US release censored from the player's copy of the "Breath of Fire IV Uncensored" patcher (GPLv2, not shipped here): its patches go into the player's own disc image in place (a grown map moved to the track's end, the game's file table pointed there), then setup recompiles. With `--jp <Japanese Track 1 .bin>` the third scene too (Emperor Soniel, AREAD145), built from the Japanese release exactly as the patcher's transfer1 does (output checked byte for byte), with the patcher's GAME2 pointer fix in GAME.EMI. Only the moved files' table entries change in the executable. The patcher's own executable deltas only re-lay its rebuilt image and are not applied.

## Fixes
- Crater and the translucent dragon at the start of the game (Vulkan): the scene copies part of VRAM every frame. Those copies now stay on the GPU (`vk_move`, including copies that wrap past VRAM's edge) instead of bringing up to ~12 GB per 1000 frames back to the CPU, and the upscale pack's VRAM check hashes each texel area once, only for areas the queued draws read, and an area rewritten all the time (a screen copy) at most every 100 ms. On Vulkan, a draw that takes texels VRAM's pending draws just wrote only waits for those CPU draws (not for the GPU), and a VRAM draw over texels the queued GPU draws read puts them on the device first instead of drawing the queue (`vk_freeze`). Uncapped, the crater's worst stretch went from ~28 to ~55 frames/s, the end of the scene from ~37 to ~55-65, and the stretch before it from ~46 to ~80. The dragon now shows translucent as in the software renderer (it came out dark).
- Test autopilot: `area N` makes every later random battle take its enemies from `BWORLD/AREAB<N>.EMI` (the map's own area otherwise), and each battle's enemies are logged, so any random formation can be reached without a save (`fight start` until the group shows). Debug only: nothing changes without the command. Example: `area 91` gives the Gonghead / Scavengr / Shadow groups on 080c.
- Replays (`BOF4_REPLAY` with `BOF4_DEBUG_DIR`) retake the F12 snapshots the recording marked, at the same presents.
- Movies showed only white (sound only) with GPU drawing and a resolution scale above 1: once the window's texture had been fed from the device, a picture from the CPU (a 24-bit movie frame) was dropped. The texture now goes back to a CPU-written buffer.
- Room warp (CHEATS): a party that lands in a wall or off the grid of the new map is sent, by the game's own map request, to the nearest floor cell.
- `BOF4_HIDDEN=1` runs the game with its window hidden (Vulkan still on), for test runs that should not cover other programs.
- `fps_counter = true` in `bof4.ini` was ignored (a general `[window]` rule caught it first). The FPS counter now starts on from the file too.
- The game keeps running when its window loses focus (pause when unfocused is off by default).

- The scene glow (`scene_glow`) applies only to the field and battles: the title (Capcom logo) and menus no longer turn white at high glow.
- Title words drawn clean (no grain), "Attack" no longer drawn as "Memory Card", "slot 1" no longer clipped, "?" no longer doubled, Memory Card label's black box, side lines on the title in widescreen.
- Map tags (`assets/map_tags.tsv`, `qol/map_tags.odin`): each map's id with tags (sky, desert, cave, interior, night). God rays show only on `sky` maps and the heat haze only on `desert` maps. An unlisted map has neither. `BOF4_MAP_TAGS=1` prints each map's id and tags as it loads, to fill the table.
- Night maps (tag `night` in `assets/map_tags.tsv`): a darker (70%), cool, paler colour grade. No god rays. The moon (lower, from another side) in place of the sun. The scene light at 70% and the sprite rim at 60%. The automatic lights (fires, lamps) at 1.6x, up to 100%. No map is tagged `night` yet.
- God rays held to the world, Octopath-style: a few cones of hazy light placed on the map (a fixed hash per 8-tile cell, 14% of cells), each rising from its foot on the leader's ground level, leaning a little toward the sun, projected with the game's view (`qol/sun.odin` sky_beams, where `CAM_TARGET` is in units twice the view's). Each cone opens as it falls, is strongest high and dissolves before the ground, where it leaves a warm pool. Inside, a broad and a thin streak side by side, and each breathes slowly. The scene round a beam is dimmed a little (up to 43% at full strength) so the beam glows by contrast. `BOF4_SKY_DEBUG=1` prints the beams.
- God ray cones softer and fainter: a wider, smoother body, the streaks inside much weaker, gain 1.2 to 0.85.
- God rays end on the ground: each cone runs down to its foot and stops there in a warm pool, fading only up into the sky. Shorter (2400 up), and faded out as its foot leaves the view, so a beam is never seen cut by the screen. Cells of 6 tiles, 28% with a beam.
- God rays slanted on screen as Octopath's (0.85 across per pixel down, from the sun's side as the view shows it, and their feet stay on the world's ground), 260 PS1 pixels long. The pool on the ground and the light at the foot much softer.
- God rays less slanted (0.45 across per pixel down) and 320 pixels long. Strongest high, thinning out as they come down to almost nothing by the ground (the pool there faint).
- Cloud shadows (Vulkan renderer, `[window] cloud_shadows`, 0 to 1, HD-2D preset 50%): soft dark patches of drifting noise on the ground, held to the world (each pixel taken to the ground plane at the leader's level through the inverse of the plane's projection, `qol/sun.odin` ground_map), about 10 tiles across, darkening up to 55%. Only on `sky` maps that are not `night`. The god rays are weaker under a cloud, so they show in the gaps.
- Cloud shadows rounder: five turned octaves of smooth noise, the place warped by another, softer edges (no grid showing).
- Cloud shadows fixed: their noise hashed with integers (the sin hash broke them into triangular shards on the GPU). Now three turned octaves, gently warped, as big soft round masses with clear sky between (about 12 tiles).
- Map tags filled in for 169 maps (143 sky, 27 desert, 16 cave, 6 interior, 4 night), from `tools/assets/map_survey.py`, which photographs every field map with the autopilot (`docs/capturas/mapas/<id>.jpg`).
- `map_survey.py --dark` retries the maps whose picture came out black at other tiles (66 of 91 now show the map). `tools/assets/map_tags_picker.py` makes `docs/capturas/mapas/escolher.html`, a page with a box per tag for each map left out of the table, building the lines to paste.
- Map tags: 149 more maps tagged by hand from the picker page. 318 in all.
- Cave and interior maps (tags `cave`, `interior`): light, not colour (no grade). A cave: scene light 85%, sprite rim 70%, the automatic lights (torches) 1.5x, contact shadows (AO) 1.6x, dust motes 1.6x. An interior: scene light 95%, rim 85%, lamps 1.25x, AO 1.4x, dust 1.3x. Night wins over both. Before/after pictures in `docs/capturas/caverna_interior/`.
- Map tags fixed: 046b is an open cliff (`sky`, was `cave`), 0495 a tower over a void (no tag, was `interior`).
- Light shafts in caves (tag `cave_rays`: 0409, 0438, 0457, 0496): the sky's god rays, same slanted soft cones, falloff and thinning toward the ground, but faint (a haze you barely notice) and in the lantern's warm tint, with a slight lift where they land. The dust motes inside them sparkle softly. At most three. Cells looked for further out (7x7) and more often (45%), and a beam is left out when its foot is on raised rock (a wall's top), within 700 units of the leader, or when it crosses the leader on screen, so the lantern's light round the leader is unchanged. With the god rays option. None at night. Captures in `docs/capturas/raios_caverna/` (0444_depois.jpg: the sky's beams on a forest, for comparison).
- Tree shadows (`canopy_shadows`) keep to the ground: what stands above it (the crowns themselves, walls, rocks) takes less the higher it is, none from 160 units up, so crown tops are no longer darkened.
- Torch shadows (Vulkan, `[window] torch_shadows`, panel "Torch shadows", HD-2D 60%, needs character shadows on): near a torch or fire (the automatic point lights) a character casts a second ground shadow away from it, longer the farther away, fading with the distance and the light's strength. The sun's shadow weakens by up to 80% of the torch's, so by a fire its shadow wins. The cave lantern casts none (the leader carries it). `BOF4_TORCH_DEBUG=1` prints the lights and the shadow's way. Pictures in `docs/capturas/sombra_tochas/`.
- Torch shadows clearer: a silhouette the body's width (not widened), longer (from the whole sprite's 0.6 share of its height at the light to 1.4 at its reach), sharper (less blur toward its end) and darker, held to its end. A shadow running down the screen was cut off by the depth test just past the feet (the ground there is nearer than the sprite's plane). Torch shadows are no longer depth-tested there (the ground test still keeps them off walls).
- Torch shadows as one body: every part of a character (its head is often drawn apart from its body) is cast from the same pivot, the art's own bottom (its lowest solid texel's row, kept per anchor across the frame), so the silhouette starts at the feet instead of below them, with no second piece by the waist. They are drawn at the end of the walk, after the ground nearer the camera that the game draws after the sprite and that covered the first part of a shadow running down the screen, and only over that walk's scene. Sharp at the feet, softer toward the end.
- Shade from the sun (Vulkan, `[window] sun_occlusion`, panel "Shade from the sun", HD-2D 100%): a character under a roof, an arch or beside a wall on the sun's side loses the sun's light on it (relief, rim) and its sun shadow on the ground (the game's blob stays). Torches and the cave lantern still light it. Each sprite part marches a short way toward the sun in view space through the depth buffer (10 steps, two blocked in a row count). One place per character: a body's height above its feet's row, which both of its stacked quads share, so the whole character is in or out as one (sprites without that plane fall back to each part's box). No fade over frames (the GPU keeps no state per sprite). In shade the character is also darker and cooler (up to 20% off, a multiply), so it reads as in shade. `BOF4_SUN_OCCL_DEBUG=1` tints the shaded characters magenta and prints the view. Picture: `docs/capturas/sol_bloqueado/1003_no_sol_x_na_sombra.jpg`.
- Sprite relief and rim: no line across a character where its two stacked quads meet. Texels past a quad's own were taken as the sprite's clear edge, so the seam lit up as an edge. They now count as solid.
- Sprite relief reworked: it never darkens the art. The side facing the light gets the light screened over it (warm white from the sun), most toward the dome's edge, so characters look lit rather than shaded. In caves the leader's lantern does this instead of the sun (orange, by its reach, the lamp held at the chest, `render.lamp_view`, `lamp_scr`).
- Forests (tag `forest`, 42 maps tagged from the map survey): falling leaves (`[window] falling_leaves`, panel "Falling leaves", HD-2D 50%), a few green to yellow-brown leaves tumbling down and across on the wind, over the scene only. Tree shadows (`[window] canopy_shadows`, "Tree shadows", HD-2D 50%), dappled crown shade held to the world (as the cloud shadows), smaller and sharper, with sun flecks, swaying a little, weaker on raised things. Not on night maps. Vulkan only. Pictures in `docs/capturas/florestas/`.
- Water reflections (prototype, tag `water` on 13 maps: 045d, 045e, 046f, 0484, 0491, 04aa, 0806, 080d, 080e, 084a, 1011, 1019, 101b): `[window] water_reflections`, panel "Water reflections", HD-2D 60%. Water is known by its texture: on a tagged map each textured 3D face is classed once by the texel rectangle it takes (water when a third of its sampled texels are water-coloured), marked in the primitive and kept in the depth buffer's lowest bit, so plants, splashes, clothes and blue stone no longer count as water. `assets/water_textures.tsv` overrides a texture yes or no (`BOF4_WATER_DEBUG=1` prints the keys). On a water pixel (lying on the ground) `frame.comp` turns the camera's ray up at the water and walks it across the screen a PS1 pixel a step. Each pixel on the way is taken to the world by its own depth, mirrored in the water's plane and projected back, and the one whose mirror lands on the water pixel is the reflection. Things standing clear of the ground count from 4 units above the water. Things seen only by their raw depth (a bridge, a bank) from 40. Foam (pale, water-coloured) mirrors nothing. Heights come from each point's own place, so sprites (coarse or flat depth) mirror whole and at their true size, not in pieces or streaks. The walk takes four PS1 pixels a step (at most 40) and halves down to the crossing, once per 2×2 block of pixels (shared in the workgroup). The water's own bright texels no longer mirror as white specks. Caustics on the water (same strength): two nets of light lines held to the world, drifting slowly apart, the lower one smaller and fainter, cells of 150 units, each line a soft core with a wide soft glow, brightening in proportion to the water's colour. At 6x, open sea goes from ~130 to ~90 fps uncapped, a river very little. A slow, mostly sideways ripple. Stronger the flatter the view (Fresnel). Faint at the screen's edges. Vulkan only. Pictures in `docs/capturas/reflexo_agua/`.
- Widescreen: a field's sky backdrop (textured rectangles narrower than the screen, drawn before the scene, as in 0400) is no longer narrowed like the interface. It stretches with the scene and fills the wide picture's sides instead of leaving them black.
- Detail 9x (`[window] detail = 9`, 2880×2160 for the 320×240 picture, for 4K screens): about 2.2 GB of video memory. The render scale's cap (`RENDER_SCALE_MAX`) replaces the old limit of 8.
- Widescreen sides of 2D screens (title, menus): the outer bands' colour is worked out in the frame pass on the GPU, so the frame is no longer read back each present for it.
- Cave lantern (Vulkan renderer, maps tagged `cave`, not `lava` or `night`), Octopath-style: the leader carries a lamp. Each scene pixel is taken to the ground plane (the cloud shadows' ground map) and darkened by its distance from the camera's target: a warm pool about 5 tiles across round the leader, fading smoothly into a cool penumbra at 60% (never black). Glowing pixels are spared. The flame flickers faintly (less with reduce flashes). Strength follows the automatic lights option (off at 0). `render.lantern_hook` (`qol/map_tags.odin` cave_lantern), `frame.comp` (clouds.yzw).
- World place per pixel (Vulkan renderer, `frame.comp` world_at): a scene pixel standing clearly nearer than the ground plane under it (a wall, a raised floor, a person) is taken to the world from its own depth through the inverse of the view (`qol/sun.odin` world_map). The rest stays on the smooth ground plane. The cave lantern measures the true distance from the lamp (height counting 0.6), so the floor the leader stands on is lit and a lower floor beside it falls into the dark. The cloud shadows fall on raised ground where it stands. The lamp is on the leader's field object, not the camera's target, so it holds under the game's fixed cameras. The frame pass now keeps the depths of the last walk that had them, so contact shadows (AO) no longer drop out when a later walk (the HUD, text) runs without depth: AO shows in many frames it was missing from. `BOF4_LAMP_DEBUG=1` prints the lamp's place and the depth keys.
- Cave lantern in the see-through hole: the hole the game cuts round the leader shows the floor past the wall (with no depth of its own), which took the full light while the wall round it took its own, so the lantern drew a hard orange ring. Now both the hole and the occluders before the leader near it on screen take the light by their distance from the leader on screen (0.62 of the reach at the hole's edge), so the light runs on across the edge. The step there is back to the game's own see-through edge (040b: about 3.4x, was 7x).
- Lava glows (Vulkan renderer, tag `lava` in `assets/map_tags.tsv`, on 0422, 0423 and 0424): on those maps the bright warm texels of the world's faces are lit from within (not shaded by the scene light, red and orange raised), and the post pass leaves them out of the contact shadows, the cloud shadows and the dimming round god rays, and blooms them with the glow effects. Each lava face is a point light, so the rock and the party nearby take its orange, with a slow swell (about 0.3 Hz) rather than a fire's flicker. Its strength follows the point lights option (off at 0). Halved swell under reduce flashes.
- Sprite relief (Vulkan renderer, `[window] sprite_relief`, 0 to 1, HD-2D preset 60%, panel GRÁFICOS › Imagem, next to the sprite rim): each sprite texel's normal is guessed in the draw shader from the art itself, with no textures made: its distance to the sprite's clear edge each way (up to 4 texels) bends it outward as a dome, and its four neighbours' brightness adds fine relief. The sun shades it about its flat value (lit side up to 1.3x, far side down to 0.7x), and the automatic lights light the side turned toward them. The cave lantern (a post pass) does not use it. No measurable frame-rate cost. Pictures in `docs/capturas/relevo_sprites/`.
