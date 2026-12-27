# Branding

Hermes Otto Config uses a retro terminal look: phosphor green, restrained status
colors, monospaced ASCII, and no photographic decoration. The visual identity
should make the tool recognizable without making security output harder to read.

## Palette

These tokens match the owner's site palette and the RGB values in
`lib/common.sh`.

+----------------+----------+-----------------------------------------------+
| TOKEN          | HEX      | USE                                           |
+----------------+----------+-----------------------------------------------+
| Primary green  | #00ff41  | Banner, success, key accents, active states.  |
| Dim green      | #007a20  | Secondary labels, timestamps, quiet borders.  |
| Background     | #0a0a0a  | Web examples and terminal-style surfaces.     |
| Amber          | #ffb000  | Warnings and dry-run actions.                 |
| Red            | #ff3355  | Failures and destructive-action warnings.     |
| Text           | #f5f5f5  | Primary light text on dark surfaces.          |
+----------------+----------+-----------------------------------------------+

Use primary green for meaning as well as decoration. Long prose remains in the
text color; dim green is for secondary information, not dense paragraphs. Amber
always signals caution and red always signals failure or danger. Do not recolor
errors green to preserve the theme.

The background token applies to terminal-style web surfaces and screenshots of
text interfaces. The CLI does not repaint the user's terminal background.

## Terminal usage

- Use ASCII for banners, tables, flow diagrams, and separators.
- Keep output aligned and concise; color must never be required to understand a
  result.
- `NO_COLOR=1` disables color. Non-interactive standard output also disables
  color so redirected logs do not contain escape sequences.
- Keep `[ ok ]`, `[info]`, `[warn]`, `[fail]`, and `[dry ]` recognizable without
  their colors.
- Respect the existing logging helpers instead of printing ad hoc ANSI sequences.
- Prefer understated separators to nested boxes or decorative animation.

CSS-compatible token definitions for project-owned web material:

```css
:root {
  --otto-primary: #00ff41;
  --otto-dim: #007a20;
  --otto-background: #0a0a0a;
  --otto-amber: #ffb000;
  --otto-red: #ff3355;
  --otto-text: #f5f5f5;
}
```

## ASCII banner

The canonical banner is `assets/banner.txt`. The README begins with its contents
in a fenced `text` block; the CLI prints the same asset through `otto_banner`.

Regenerate it with [pyfiglet](https://github.com/pwaller/pyfiglet) through `uvx`:

```bash
uvx --from pyfiglet pyfiglet "OTTO CONFIG" -f slant
```

To replace the checked-in asset, write that exact output directly:

```bash
uvx --from pyfiglet pyfiglet "OTTO CONFIG" -f slant > assets/banner.txt
```

Do not manually reshape individual letters, switch fonts, add a shadow, or use a
different spelling. If regeneration changes the banner, update the README copy
in the same change. Use `--no-banner` in scripts or small terminals.

## README and repository presentation

Allowed visual elements:

- The ASCII banner at the top of the README.
- Plain ASCII box tables and separators for structured terminal-friendly data.
- Shields.io badges for repository facts and build state.
- Small, purposeful ASCII diagrams in technical documentation.

Do not use photographs, rendered image banners, AI-generated hero art, or logo
wallpapers. Badges are status labels, not substitutes for a banner.

For custom Shields.io badges, use `style=for-the-badge` and `00ff41` as the badge
color. Where a Simple Icons logo is useful, set `logoColor=white`; do not add a
logo solely to fill space. The CI badge may reflect GitHub's live status color.
Keep badge links useful: the workflow, license, contribution rules, CI file, or
support matrix rather than an unlinked decoration.

## Voice

Write like an operations runbook maintained by a careful engineer:

- State exactly what changes, what does not, and how to recover.
- Prefer concrete ports, paths, commands, and constraints over broad claims.
- Distinguish implemented behavior from roadmap candidates.
- Do not claim certification, invulnerability, or a live support matrix based
  only on fixtures.
- Always describe Hermes Otto Config as independent and not affiliated with or
  endorsed by Nous Research.
