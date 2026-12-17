# Fleurs Boss Health Bar Framework

[Subscribe to Fleurs Boss Health Bar Framework on Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3857535571)

*Suus cuique honos.* — To each their due honour.

Give a dragon a crown of bone, a knight a shield, and a machine a bank of warning lamps. The framework draws the health bar; the encounter decides when the battle begins.

**For players:** The framework works on its own. It supplies a common bar for every unregistered `Special` boss. For ten designs drawn expressly for the original encounters, install [Fleurs Vanilla Boss Health Bar](https://steamcommunity.com/sharedfiles/filedetails/?id=3857535700) alongside it.

**For mod authors:** A registry entry and a set of images suffice for a custom bar. Add a client-side Lua script only if the design calls for live shields, changing forms or animation beyond health thresholds.

## Acknowledgements

All artwork in this framework was drawn by **yLinKis**. Our heartfelt thanks for every detail of the common bar, from the frame to the last sliver of health.

## Installation

**Requires [Asterbound](https://github.com/ErodeesFleurs/Asterbound).** The original Starbound client alone cannot run this framework. [Download the latest Asterbound release](https://github.com/ErodeesFleurs/Asterbound/releases/latest) and choose the package for your platform.

Place the mod folder or its `.pak` in the Asterbound `mods` directory, then restart the game completely. On Linux, the unpacked folder normally lives here:

```text
~/.local/share/asterbound/mods/fleurs-boss-health-bar-framework/
```

Look for `[BossBar] framework loaded` in the client log. The framework replaces the `SpecialHealth` pane so that each boss has only one bar. `TargetHealth` still handles ordinary `Default` targets.

In multiplayer, each player who wants the HUD needs the framework and the relevant artwork. The authoritative monster controls its damage-bar state. To use automatic `forced` activation, install the framework and the registration on the server as well.

## A mod author's first bar

Declare `fleurs_boss_health_bar_framework` in your mod's `_metadata.requires`. In your own mod, create `/interface/bossbar/registry.config.patch`. This example gives `voiddragon` a two-part bar whose crown cracks at half health. Supply the four images at the paths shown.

```json
{
  "bosses": {
    "yourmod:void_dragon": {
      "monsterType": "voiddragon",
      "activation": "native",
      "style": "yourmod:dragon",
      "priority": 10,
      "styleOverrides": {"nameStyle": {"fontSize": 12, "color": "#f4f6fb"}}
    }
  },
  "styles": {
    "yourmod:base": {
      "anchor": "Bottom",
      "screenMargin": 16,
      "barWidth": 420,
      "barHeight": 64,
      "fillMode": "outer",
      "track": [8, 170, 250, 412],
      "fillUnderOverlay": true,
      "fillSmoothing": 0.06,
      "damageTrail": true
    },
    "yourmod:dragon": {
      "extends": "yourmod:base",
      "images": {
        "background": "/interface/yourmod/track.png",
        "fill": "/interface/yourmod/health.png",
        "overlay": "/interface/yourmod/dragon.png"
      },
      "phases": [
        {"belowOrEqual": 0.5, "images": {"overlay": "/interface/yourmod/cracked.png"}}
      ]
    }
  }
}
```

Use namespaced keys for registrations and styles. `monsterType` must match the case-sensitive `type` inside the `.monstertype` file, which need not match its filename.

### When the bar appears

| `activation` | Behaviour | Choose it when… |
| --- | --- | --- |
| `native` (default) | Shows the bar only while the monster reports `Special`. Leaves its scripts untouched. | The encounter already controls its own bar. |
| `forced` | Sets `Special` after the monster's `init` and also displays the bar in `None`. | The monster has no boss-bar logic of its own. |

Neither mode treats `Default` as a boss bar. There is no additional distance or camera check. A `forced` bar can appear before combat or remain after a retreat. Only use it where that is intended.

**Upgrading from 0.30.x:** Registry schema 2 replaces `attach` with `activation`. To retain forced behaviour, replace `"attach": true` with `"activation": "forced"`. To change only the artwork, use `native` and remove any manually appended adapter.

If several entries claim the same type, `forced` wins over `native`, then higher `priority` wins. A tie goes to the lexicographically first registration key. The log names the winner. For `forced` entries the post-load installer applies `/scripts/bossbar/attach.patch` to append `/scripts/bossbar/adapter.lua` at runtime. It does not edit the monster files on disk.

### Where the bar appears

The default limit is three visible bars (`defaults.maxCount`). Existing bars keep their places. Vacancies go first to higher priority, then to the nearer monster, then to the lower entity ID. A hidden bar (`show = false`) keeps updating without taking a visible slot.

`discoveryInterval` defaults to 0.2 seconds. Only registries with a `forced` entry also scan `None` entities, every 1 second by default (`noneInterval`). Neither interval slows health updates for tracked monsters.

Bars start at the top unless `anchor` is `Bottom`. `screenMargin` sets the horizontal clearance and the distance from the chosen edge; the default is 40 interface pixels. The group shrinks to fit the available space.

## The painter's guide

`extends` inherits a style. Objects merge field by field; arrays such as `track` and `phases` replace the inherited array in full. `styleOverrides` applies to one registration. A missing parent or a cycle logs an error and falls back to the default bar.

List `phases` in ascending threshold order. The first phase for which `health / maxHealth <= belowOrEqual` wins. For each image, the presentation script takes precedence over the phase, then the base style.

### Artwork and motion

Draw `background`, optional `underlay`, `fill` and `overlay` on a common canvas of `barWidth` by `barHeight`. The framework draws them in that order. `barInset` narrows the track, fill and layers equally on both sides, leaving the overlay at full width. Set `showSubtitle` to `false` to keep the name alone.

| `fillMode` | As health falls… |
| --- | --- |
| `left` | The right edge retreats towards the left. |
| `right` | The left edge retreats towards the right. |
| `center` | Both edges retreat towards the middle. |
| `split` | The two ends of the source image meet in the middle; the centre of the source is cropped away. |
| `outer` | Two independent rails shrink towards their inner stops. |

For the first four modes, `fillAnchor` can override placement with `Left`, `Right` or `Center`. By default `left` and `right` use their own sides, while `center` and `split` are centred.

`fillSmoothing` is the exponential smoothing time constant in seconds (default `0.1`). Larger values give a slower response. With `damageTrail: true`, a hit briefly brightens the fill and leaves a fading copy of the same artwork. The trail follows the bar immediately, even on successive hits. Healing, a change in maximum health or `resetTrail = true` clears it.

### Two rails and a central ornament

For `outer`, read `track` from left to right: **left edge, left stop, right stop, right edge**, all in design pixels. In the example, the left rail spans 8–170 and the right spans 250–412. Each retains at least one physical pixel while health remains. Without `track`, use `fillGap` for a symmetrical gap.

- **Solid centre:** Leave `fillUnderOverlay` off to keep the gap between the stops empty.
- **Openwork centre:** Set `fillUnderOverlay` to `true`. The halves meet beneath the ornament until health reaches zero. Place the stops where the last sliver of health will still be visible.
- **Painted end caps:** `fillSourceInset` sets the transparent margin to skip at each end of the source image. Use `0` if the caps reach the outermost columns. Omit it to sample from the track's outer edges. Health, trails and `outer` shields use the same rule.

### The common bar and the original layout

The built-in `fleurs:generic` style crops only the transparent vertical margins of its 320 × 64 artwork at draw time. To give unregistered `Special` bosses the original horizontal layout instead, use this top-level registry patch:

```json
{
  "fallbackStyle": "default"
}
```

The `default` style reads `/interface.config:specialDamageBar`, including offsets, text settings, `fillTime` and `multibarSpacing`. It places names above the bars at the bottom of the screen. The original 320 × 13 background uses `/interface/specialbar.png`; `/interface/specialbarfill.png` stretches from 1 × 7 to a full width of 314 pixels. The name size defaults to 14 rather than 18; override `styles.default.nameStyle.fontSize` to change it.

Set `styles.default.nativeSpecialBar` to `false` to use the custom renderer instead. `backgroundColor` and `fillColor` supply the plain track and fill when the artwork is unavailable.

## A living bar: client-side Lua

Set the style's `presentation` field to a script path such as `/scripts/yourmod/dragon.lua`. Register a callback with `BossBarPresentation`; Asterbound's `require` does not return a module value. This example shows a thin, centred ward while the monster has the `cultistshield` effect.

```lua
BossBarPresentation(function(ctx)
  local data = ctx.data
  if not data.ward then
    data.ward = {
      subtitle = "Warded",
      layers = {{
        id = "ward", value = 1, color = "#66ccff",
        fillAnchor = "center", height = 4, instant = true
      }}
    }
  end
  local actor = world.entity(ctx.view.id)
  if actor and actor.uniqueStatusEffectActive and actor:uniqueStatusEffectActive("cultistshield") then
    return data.ward
  end
end)
```

`ctx` supplies `view`, `health`, `maxHealth`, `ratio` (0–1), `dt` and `time` in seconds since tracking began. `hit` falls from 1 to 0 after a hit. `phase` is the matched phase index or 0. Treat `ctx.style` as read-only; use `ctx.data` for per-entity state and reusable tables.

| Return field | Meaning |
| --- | --- |
| `fill` | Override the main health fraction, from 0 to 1. |
| `subtitle` | A second line below the name. |
| `images` | Override any of `background`, `underlay`, `fill` and `overlay`. |
| `layers` | Up to eight additional fills, drawn in array order within each pass. |
| `fx` | Up to eight foreground sprites, drawn last in array order. |
| `show` | Set to `false` to hide the bar without stopping the callback. |
| `resetTrail` | Set to `true` when a fresh health pool replaces the old one. |

Each layer needs a `value` from 0 to 1 and either `color` or `image`. Use `height`, `fillMode` and `fillAnchor` to shape it. Layers normally sit between the fill and the overlay. `aboveOverlay = true` brings a layer to the front; `instant = true` bypasses smoothing. A unique `id` preserves smoothing across reordering. Without one, the array index serves as the ID.

An effect takes the form `{image = "/interface/yourmod/spark.png", x = 12, y = 6, width = 8, height = 8, alpha = 0.8}`. Coordinates start at the top left of the artwork. Dimensions default to the full bar and opacity to 1.

Use synchronised client state. The framework has no server-side state polling API. Avoid calling `world.entitySnapshot` or `world.callScriptedEntity` every frame.

## A trial run

In a disposable test world, use the following command to give an unregistered Peblit a `Special` bar for one spawn:

```text
/run world.spawnMonster("peblit", player.position(), {scripts={"/scripts/bossbar/adapter.lua"}, aggressive=true})
```

Expect the common bar. For a `native` registration, test the actual encounter **without** the adapter. Check the opening dialogue, first attack, retreat and return. Inspect the artwork at full health and again at 1%: an ornate frame can hide the last sliver.

Restart after changing the registry. For distribution, pack the mod with `asset_packer` and include `_metadata` at the archive root.

## Licence

The source code and configuration files of **Fleurs Boss Health Bar Framework** are free software. You may redistribute and modify them under the terms of the [GNU General Public License](LICENSE) as published by the Free Software Foundation, either version 3 of the License or, at your option, any later version (`GPL-3.0-or-later`).

This licence covers only the code and configuration. It grants no rights to the artwork by **yLinKis** or to screenshots. To reuse or redistribute those images, obtain separate permission from the respective rights holders.
