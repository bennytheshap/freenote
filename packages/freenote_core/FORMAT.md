# The `.freenote` file format, version 1.0

This document specifies the `.freenote` package written and read by
`freenote_core`. The key words MUST, MUST NOT and SHOULD are used as in
RFC 2119. Format 1.0 is not frozen yet; see [Known limitations](#known-limitations).

## 1. ZIP layout

A `.freenote` file is a ZIP archive with these entries:

| Entry | Contents | Compression |
| --- | --- | --- |
| `manifest.json` | The manifest (section 2). Required. | deflate |
| `main.json` | The presentation snapshot (section 3). Required. | deflate |
| `history/ops.jsonl` | The op log (section 4). Optional. | deflate |
| `Data/<identifier>` | Media bytes, flat, keyed by resource identifier. | stored |
| `Fonts/...` | Reserved for embedded fonts. | deflate |

Media under `Data/` is stored uncompressed (it is usually compressed
already). Readers MUST accept both stored and deflated entries anywhere.

Any other entry, directory entries (names ending in `/`) included, is kept
as it is and written back unchanged by writers that do not understand it.
A media entry with no resource referencing it is kept too.

### Entry names

Every entry name, and every media identifier, MUST be a safe relative path:

- no backslash (`\`);
- no leading `/`;
- no drive prefix such as `C:`;
- no `..` path segment.

A reader MUST refuse a package containing an unsafe name. A media
identifier MUST NOT be empty or end in `/`. Names of extra entries MUST NOT
collide with the layout above (`manifest.json`, `main.json`,
`history/ops.jsonl`, or a non-directory name under `Data/`).

### Size limits

Before decompressing anything, a reader checks each entry's declared
uncompressed size and their running total, reading only the ZIP's central
directory. This covers every entry, symbolic links included, since some ZIP
readers inflate link entries while listing the archive. `freenote_core` refuses a package
in which one entry declares more than **2 GiB** or all entries together
declare more than **4 GiB**, and never inflates an entry past its declared
size.

## 2. Manifest

`manifest.json` is a JSON object:

```json
{"format": "freenote", "format_version": "1.0", "generator": "Freenote 0.1.0"}
```

- `format` (string, required): MUST be `"freenote"`.
- `format_version` (string, required): `"<major>.<minor>"`.
- `generator` (string): the writing application and version; informative.

Unknown manifest fields are allowed and ignored.

## 3. `main.json`

`main.json` is a JSON object: the whole presentation as one document,
described by the JSON Schema
[schema/freenote-1.0.schema.json](schema/freenote-1.0.schema.json). In short:
it mirrors the `.keyx` presentation model; every object of a known type
carries `"type_identifier": "org.getdown.freenote.content.<name>"`; every object
allows additional properties, which readers keep and write back.

### Stylesheet

`stylesheet` is an *untagged* object (no `type_identifier`), so a presentation
without styles writes `"stylesheet": {}`, exactly as before this section was
added. Every key is optional and omitted when empty:

- `palette`: array of colours (`color` unions).
- `paragraph_styles`: array of `{"name", "character", "paragraph"}`
  (`paragraph-style`; `character` is `character-properties`, `paragraph` is
  `paragraph-properties`). Names are unique; paragraphs refer to a style by
  `style_name`.
- `object_styles`: untagged object keyed by `text`, `shape`, `line`, `image`,
  each an array of `object-style`: `{"id", "name"?, "fill"?, "stroke"?,
  "shadow"?, "opacity"? (0..1, omitted when 1), "text_color"?, "mask"?}`.

Unknown keys at every level are preserved. A malformed part (a non-array
`palette`, an `opacity` outside 0..1, an unrecognised `object_styles` kind)
is kept verbatim and written back untouched rather than failing the open.

## 4. `history/ops.jsonl`

The op log: one JSON object per line (UTF-8, `\n` separated), in the order
the writer applied them. Blank lines are ignored. Two op kinds exist:

```json
{"op": "create", "id": "<ObjectId>", "type": "<node type>", "stamp": [<counter>, "<actor>"]}
{"op": "set", "id": "<ObjectId>", "key": "<prop key>", "value": <JSON>, "stamp": [<counter>, "<actor>"]}
```

- `id`: the target node id (a string; Freenote writes 26-character Crockford
  base32 ids, but any string is valid).
- `stamp`: a Lamport stamp `[counter, actor]`; `counter` is an integer,
  `actor` a string. Stamps order by `counter`, then by `actor` (string
  comparison). Each op has a unique `(stamp, id, key)`.
- `create`: creates node `id` with a fixed `type`. A second create of an
  existing id is ignored.
- `set`: sets property `key` of node `id` to `value` (any JSON value). The
  write with the greatest stamp wins (last-writer-wins register). A `set`
  that arrives before the node's `create` is held until the create.

Applying the same set of ops in any order, any number of times, gives the
same state. The op grammar is closed: a reader MUST fail on an unknown op
kind (`freenote_core` throws `FreenoteFormatException`).

## 5. Precedence

When the package holds a `history/ops.jsonl` with at least one op, **the op
log is the source of truth** and `main.json` is a snapshot derived from it,
written for tools that do not replay ops; readers that replay the log
ignore `main.json`'s content (it must still be a JSON object). A tool that
edits `main.json` MUST drop `history/ops.jsonl`, or its edits are lost on
the next open.

A package without the op log, or with an empty one, is opened from
`main.json`: the reader seeds a new store from it with ops stamped by the
opening user's actor.

## 6. Store layout

The op log builds a tree of nodes. This is the layout the ops describe.

### Nodes and lists

The root node has id `presentation` and type `presentation`. Node types:
`presentation`, `layout`, `slide`, `textbox`, `shape`, `image`, `group`.
A node of any other type under `contents` or `children` is an object of a
variant this version does not know (see `unknown_raw`); under `layouts` or
`slides` it is skipped.

Children are kept in named lists:

| Parent | List | Children |
| --- | --- | --- |
| presentation | `layouts` | layout nodes |
| presentation | `slides` | slide nodes |
| layout, slide | `contents` | canvas objects, back to front |
| group | `children` | canvas objects, back to front |

### Reserved keys

- `$position`: `{"parent": <id>, "list": <name>, "key": <order key>}`, or
  absent/`null` for the root. Children of a list are ordered by `(key, id)`
  (string comparison). Order keys are fractional-index strings over
  `0-9A-Za-z` that never end in `0`. A node whose ancestor chain has a cycle
  is not shown.
- `$deleted`: `true` when the node is deleted (a tombstone). Its subtree is
  kept, so restoring the node restores the subtree.

### Property keys

Absent properties take their defaults. Nested values are single registers
holding the model value's JSON shape (without `type_identifier`s).

- **presentation**: `slide_size` (`{"width", "height"}` plus extra keys),
  `theme_name`, `theme_ext` (map of extra `theme` keys), `stylesheet` (the
  untagged stylesheet JSON above, as a single register).
- **layout**: `name`, `background` (fill).
- **slide**: `layout` (layout name), `is_skipped`, `background` (fill),
  `presenter_notes` (text).
- **every canvas object**: `source_kind` (`user`/`placeholder`/`layout`),
  `placeholder_type`, `placeholder_ext` (extra `placeholder_info` keys),
  `is_visible`, `slide_object_ext` (extra slide-object keys), `position`
  (`{"x", "y"}` plus extra keys), `size`, `rotation`, `opacity`, `locked`,
  `geometry_ext` (extra geometry keys), `flip` (`{"horizontal": bool,
  "vertical": bool}`; its own register, written only when at least one is
  true).
- **textbox**: `text`, `fill`, `stroke`, `auto_grow` (bool; written only
  when `false`), `preset_identifier` (string; omitted when absent),
  `shrink_to_fit` (bool; written only when `true`).
- **shape**: `path`, `fill`, `stroke`, `shadow`, `text`, `preset_identifier`,
  `description` (accessibility text; omitted when absent).
- **image**: `resource`, `mask`, `stroke`, `shadow`, `description`, `crop`
  (written only when not the whole image), `preset_identifier` (string;
  omitted when absent).
- **unknown variant**: `unknown_raw`, the variant's value from `main.json`,
  kept verbatim.

The `*_ext` registers and `unknown_raw` hold values (maps or any JSON); they
are written only when non-empty.

### Optional text fields (omitted when default)

These keys are optional and written only when they differ from the default,
so files that never use them are unchanged and older 1.x readers keep them
as unknown data:

- paragraph properties `list_style`: `none` (default, omitted), `bullet`,
  `number` or `letter`. A name this version does not know reads as `none`
  and the raw value is kept and written back.
- paragraph properties `line_spacing`: a number, finite and greater than 0
  (a multiple of the natural line height; default `1.0`, omitted). Any
  other value is ignored (1.0 applies) and kept raw.
- textbox `auto_grow`: boolean, default `true` (omitted); written only as
  `false`.
- textbox `shrink_to_fit`: boolean, default `false` (omitted); written only as
  `true`. A non-boolean value is ignored (not shrunk) and kept raw.

- geometry `flip_horizontal` / `flip_vertical`: booleans, default `false`
  (omitted); written only as `true`. The object is mirrored about its
  centre, before rotation. In the store they are one `flip` register,
  independent of `position`, `size` and `rotation`, so a concurrent move and
  flip both apply. A non-boolean value is ignored (not flipped) and kept raw.
- image `crop`: `{"left", "top", "width", "height"}`, fractions (0–1) of the
  source image; default is the whole image `{0, 0, 1, 1}` (omitted). Valid
  when all values are finite, `width` and `height` are above 0, `left` and
  `top` are not negative and `left + width` and `top + height` are at most 1
  (within a 1e-9 tolerance). Any other value is ignored (the whole image is
  shown) and kept raw. Missing keys read as their default. Other keys
  inside the `crop` object are kept and written back unchanged (a crop that
  is the whole image but carries such keys is still written).

### Groups

The `geometry` of a group's children is in **slide coordinates**, not
relative to the group. A group's own `geometry` is the axis-aligned bounding
box of its children's rotated bounds, and its `rotation` is 0; editors
maintain this when they move, resize or regroup. Readers MUST NOT apply a
group's geometry (position, size, rotation or flip) to its children when
drawing or hit testing.

### Shape presets

A shape's `path` is `{"preset": name, "params": {name: number}}`. Params are
plain numbers; a missing param takes the preset's default and an unknown
preset is drawn as `rectangle`. The core stores names and numbers only; the
geometry lives in the renderer. Fractions are of the object's box (so they
survive resizing); `corner_radius` is a fraction of the shorter side.

| Preset | Params (default) |
|---|---|
| `rectangle`, `ellipse`, `triangle`, `right_triangle` | none |
| `rounded_rectangle` | `corner_radius` 0.2 (0-0.5) |
| `polygon` | `sides` 5 (3-12, integer) |
| `star` | `points` 5 (3-12, integer), `inner_ratio` 0.45 (0.05-0.95) |
| `arrow` | `head_ratio` 0.4 (0.05-0.95) |
| `double_arrow` | `head_ratio` 0.3 (0.05-0.95), per head |
| `callout` | `corner_radius` 0.1 (0-0.5), `tail_x` 0.25, `tail_y` 1.25 (tail tip, may lie outside the box) |
| `line` | `x1` 0, `y1` 0, `x2` 1, `y2` 0 (end points), `start_end` 0, `end_end` 0 (0 none, 1 arrow, 2 circle, 3 square) |

Out-of-range values are clamped by readers to the ranges above; non-finite
values read as the default.

### Unknown keys: the `u:` prefix

Keys a model object does not understand (its `unknown` map, for example a
property added by a newer version) are stored as properties of that
object's node under the prefix `u:`: unknown key `k` becomes property
`u:k`. So an unknown `"rotation"` on a canvas object is `u:rotation` and
never overwrites the geometry, and an unknown `"$deleted"` on a slide is
`u:$deleted` and never deletes it. On projection, `u:` properties go back
into `unknown` without the prefix.

An unprefixed property the reader does not recognise (written by a newer
client's ops) and a recognised property whose value is malformed also go
into `unknown`, under their own key; if a `u:` property has the same key,
the `u:` one wins.

## 7. Versions

`format_version` is `"<major>.<minor>"`.

- A 1.x reader opens any 1.x file, whatever its minor version, and refuses
  a file with a higher major version.
- Within a major version only additions older readers can carry along
  unread are allowed: new properties, node types and object variants. They
  are kept as unknown data and written back.
- The op-log grammar is closed: a new op kind, or a new field on an
  `ops.jsonl` line, requires a major version bump.
- Writers always write the version they implement (`1.0` for this
  library).

## Known limitations

These are to be decided before format 1.0 is frozen:

- **Text is a single last-writer-wins register.** A text box's whole text
  is one property, and each keystroke writes the whole text again. Two
  users editing the same text box concurrently lose writes: the later
  stamp wins entirely.
- **No log compaction.** The op log keeps every op ever applied, including
  every overwritten text value, so it grows without bound.
